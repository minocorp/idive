use crate::{
    failure::{Failure, Result},
    phone::{Interrupts, Keys, Link, Phone, Touch},
};
use idevice::core_device::{ButtonState, GENERAL_PASTEBOARD, TouchscreenContact};
use std::time::Duration;

const FRAME: Duration = Duration::from_millis(16);
const REST_BEFORE_LIFT: Duration = Duration::from_millis(80);
const LIMIT: Duration = Duration::from_secs(8);

pub const COMMAND: u16 = 0xE3;
const V: u16 = 0x19;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub x: f64,
    pub y: f64,
}

impl Point {
    fn is_on_screen(self) -> bool {
        (0.0..=1.0).contains(&self.x) && (0.0..=1.0).contains(&self.y)
    }

    fn toward(self, end: Self, progress: f64) -> Self {
        let eased = progress * progress * (3.0 - 2.0 * progress);
        Self {
            x: self.x + (end.x - self.x) * eased,
            y: self.y + (end.y - self.y) * eased,
        }
    }

    fn contact(self, touching: bool) -> [TouchscreenContact; 1] {
        let scaled = |part: f64| (part * f64::from(u16::MAX)).round() as u16;
        [TouchscreenContact {
            identity: 0,
            touching,
            x: scaled(self.x),
            y: scaled(self.y),
        }]
    }
}

pub fn touch(phone: &Phone, start: Point, end: Point, duration: Duration) -> Result<()> {
    if !start.is_on_screen() || !end.is_on_screen() {
        return Err(Failure::Invalid);
    }
    phone.run(LIMIT, async move |link: &mut Link, mut interrupts| {
        let mut finger = match link.touch.take() {
            Some(finger) => finger,
            None => link.transport.service().await?,
        };
        let mut place = start;
        let moved = slide(
            &mut finger,
            &mut place,
            start,
            end,
            duration,
            &mut interrupts,
        )
        .await;
        finger.send_multitouch(&place.contact(false), None).await?;
        link.touch = Some(finger);
        moved
    })
}

async fn slide(
    finger: &mut Touch,
    place: &mut Point,
    start: Point,
    end: Point,
    duration: Duration,
    interrupts: &mut Interrupts,
) -> Result<()> {
    finger.send_multitouch(&start.contact(true), None).await?;
    if start == end {
        return interrupts.pause(duration).await;
    }
    let frames = duration.div_duration_f64(FRAME).ceil().max(1.0) as u32;
    for frame in 1..=frames {
        interrupts.pause(FRAME).await?;
        *place = start.toward(end, f64::from(frame) / f64::from(frames));
        finger.send_multitouch(&place.contact(true), None).await?;
    }
    interrupts.pause(REST_BEFORE_LIFT).await
}

pub fn press(phone: &Phone, key: u16, modifier: Option<u16>) -> Result<()> {
    phone.run(LIMIT, async move |link: &mut Link, _| {
        press_key(link, key, modifier).await
    })
}

pub fn paste(phone: &Phone, text: &str) -> Result<()> {
    phone.run(LIMIT, async move |link: &mut Link, _| {
        let mut pasteboard = match link.pasteboard.take() {
            Some(pasteboard) => pasteboard,
            None => link.transport.service().await?,
        };
        pasteboard.set_text(text, GENERAL_PASTEBOARD).await?;
        link.pasteboard = Some(pasteboard);
        press_key(link, V, Some(COMMAND)).await
    })
}

async fn press_key(link: &mut Link, key: u16, modifier: Option<u16>) -> Result<()> {
    let mut keys = match link.keys.take() {
        Some(keys) => keys,
        None => link.transport.service().await?,
    };
    if let Some(modifier) = modifier {
        send_key(&mut keys, modifier, ButtonState::Down).await?;
    }
    send_key(&mut keys, key, ButtonState::Down).await?;
    tokio::time::sleep(FRAME).await;
    send_key(&mut keys, key, ButtonState::Up).await?;
    if let Some(modifier) = modifier {
        send_key(&mut keys, modifier, ButtonState::Up).await?;
    }
    link.keys = Some(keys);
    Ok(())
}

async fn send_key(keys: &mut Keys, key: u16, state: ButtonState) -> Result<()> {
    Ok(keys.send_keyboard(u64::from(key), state).await?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_slide_starts_and_ends_exactly_where_asked() {
        let start = Point { x: 0.2, y: 0.9 };
        let end = Point { x: 0.8, y: 0.1 };
        assert_eq!(start.toward(end, 0.0), start);
        let last = start.toward(end, 1.0);
        assert!((last.x - end.x).abs() < 1e-9 && (last.y - end.y).abs() < 1e-9);
    }

    #[test]
    fn touches_cover_the_whole_screen() {
        let corner = Point { x: 1.0, y: 0.0 }.contact(true)[0];
        assert_eq!((corner.x, corner.y), (u16::MAX, 0));
    }

    #[test]
    fn points_off_the_screen_are_refused() {
        assert!(!Point { x: 1.01, y: 0.5 }.is_on_screen());
        assert!(
            !Point {
                x: f64::NAN,
                y: 0.5
            }
            .is_on_screen()
        );
    }
}
