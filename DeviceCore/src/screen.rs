use crate::{failure::Result, phone::Phone};
use idevice::core_device::ImageFormat;
use std::time::Duration;

pub fn capture(phone: &Phone) -> Result<Vec<u8>> {
    phone.photograph(Duration::from_secs(5), async |camera| {
        Ok(camera.take_screenshot(None, ImageFormat::Png).await?)
    })
}
