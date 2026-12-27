use crate::failure::{Failure, Result};
use idevice::{
    ReadWrite, RsdService,
    core_device::{
        IndigoHidClient, PasteboardServiceClient, ScreenCaptureServiceClient,
        UniversalHidServiceClient,
    },
    remote_pairing::{
        RemotePairingClient, RpPairingFile, RpPairingSocket, connect_tls_psk_tunnel_native,
    },
    rsd::RsdHandshake,
    tcp::{adapter::Adapter, handle::AdapterHandle},
};
use std::{
    future::Future,
    net::Ipv4Addr,
    sync::{Mutex, MutexGuard},
    time::Duration,
};
use tokio::{net::TcpStream, runtime::Runtime, sync::watch, time::timeout};

pub const ADDRESS: Ipv4Addr = Ipv4Addr::new(10, 7, 0, 1);
pub const HOST_NAME: &str = "iDive";
const STACK_SIZE: usize = 8 << 20;

type Stream = Box<dyn ReadWrite>;
pub type Touch = UniversalHidServiceClient<Stream>;
pub type Keys = IndigoHidClient<Stream>;
pub type Pasteboard = PasteboardServiceClient<Stream>;
pub type Camera = ScreenCaptureServiceClient<Stream>;

pub struct Phone {
    runtime: Runtime,
    link: Mutex<Option<Link>>,
    camera: Mutex<Option<Camera>>,
    interrupts: watch::Sender<()>,
}

#[derive(Clone)]
pub struct Transport {
    pub handle: AdapterHandle,
    pub handshake: RsdHandshake,
}

pub struct Link {
    pub transport: Transport,
    pub touch: Option<Touch>,
    pub keys: Option<Keys>,
    pub pasteboard: Option<Pasteboard>,
}

pub struct Interrupts(watch::Receiver<()>);

impl Interrupts {
    pub async fn pause(&mut self, duration: Duration) -> Result<()> {
        match timeout(duration, self.0.changed()).await {
            Err(_) => Ok(()),
            Ok(_) => Err(Failure::Interrupted),
        }
    }

    pub async fn stopping<T>(&mut self, work: impl Future<Output = Result<T>>) -> Result<T> {
        tokio::select! {
            _ = self.0.changed() => Err(Failure::Interrupted),
            result = work => result,
        }
    }
}

impl Transport {
    pub fn offers<S: RsdService>(&self) -> bool {
        self.handshake
            .services
            .contains_key(S::rsd_service_name().as_ref())
    }

    pub async fn service<S: RsdService>(&mut self) -> Result<S> {
        Ok(S::connect_rsd(&mut self.handle, &mut self.handshake).await?)
    }
}

impl Phone {
    pub fn new() -> Result<Self> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(1)
            .thread_stack_size(STACK_SIZE)
            .enable_all()
            .build()?;
        Ok(Self {
            runtime,
            link: Mutex::new(None),
            camera: Mutex::new(None),
            interrupts: watch::Sender::new(()),
        })
    }

    pub fn interrupt(&self) {
        self.interrupts.send_replace(());
    }

    pub fn connect(&self, port: u16, pairing: &[u8]) -> Result<()> {
        *lock(&self.camera) = None;
        let mut link = lock(&self.link);
        *link = None;
        let mut interrupts = Interrupts(self.interrupts.subscribe());
        let transport = on_large_stack(|| {
            let opening = open_tunnel(port, pairing);
            self.wait(Duration::from_secs(25), interrupts.stopping(opening))
        })?;
        *link = Some(Link {
            transport,
            touch: None,
            keys: None,
            pasteboard: None,
        });
        Ok(())
    }

    pub fn disconnect(&self) {
        self.interrupt();
        *lock(&self.camera) = None;
        *lock(&self.link) = None;
    }

    pub fn search<T: Send>(
        &self,
        limit: Duration,
        work: impl Future<Output = Result<T>> + Send,
    ) -> Result<T> {
        let mut interrupts = Interrupts(self.interrupts.subscribe());
        on_large_stack(|| self.wait(limit, interrupts.stopping(work)))
    }

    pub fn run<T: Send>(
        &self,
        limit: Duration,
        work: impl AsyncFnOnce(&mut Link, Interrupts) -> Result<T> + Send,
    ) -> Result<T> {
        let mut link = lock(&self.link);
        let link = link.as_mut().ok_or(Failure::Lost)?;
        let interrupts = Interrupts(self.interrupts.subscribe());
        on_large_stack(|| self.wait(limit, work(link, interrupts)))
    }

    pub fn photograph<T: Send>(
        &self,
        limit: Duration,
        work: impl AsyncFnOnce(&mut Camera) -> Result<T> + Send,
    ) -> Result<T> {
        let mut slot = lock(&self.camera);
        let camera = slot.take();
        // Asking for the link only when needed lets pictures be taken while a finger moves.
        let transport = match &camera {
            Some(_) => None,
            None => Some(
                lock(&self.link)
                    .as_ref()
                    .ok_or(Failure::Lost)?
                    .transport
                    .clone(),
            ),
        };
        let (camera, picture) = on_large_stack(|| {
            self.wait(limit, async {
                let mut camera = match (camera, transport) {
                    (Some(camera), _) => camera,
                    (None, Some(mut transport)) => transport.service().await?,
                    (None, None) => return Err(Failure::Lost),
                };
                let picture = work(&mut camera).await?;
                Ok((camera, picture))
            })
        })?;
        *slot = Some(camera);
        Ok(picture)
    }

    fn wait<T>(&self, limit: Duration, work: impl Future<Output = Result<T>>) -> Result<T> {
        self.runtime
            .block_on(async { timeout(limit, work).await })
            .unwrap_or(Err(Failure::TimedOut))
    }
}

// The library's futures overflow the 512 KB stacks of dispatch queues.
fn on_large_stack<T: Send>(work: impl FnOnce() -> Result<T> + Send) -> Result<T> {
    std::thread::scope(|scope| {
        std::thread::Builder::new()
            .stack_size(STACK_SIZE)
            .spawn_scoped(scope, work)?
            .join()
            .unwrap_or(Err(Failure::Lost))
    })
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

async fn within<T, E: Into<Failure>>(
    seconds: f64,
    work: impl Future<Output = std::result::Result<T, E>>,
) -> Result<T> {
    timeout(Duration::from_secs_f64(seconds), work)
        .await
        .map_err(|_| Failure::TimedOut)?
        .map_err(Into::into)
}

async fn open_tunnel(port: u16, pairing: &[u8]) -> Result<Transport> {
    let mut pairing = RpPairingFile::from_bytes(pairing)
        .ok()
        .filter(|file| !file.identifier.is_empty())
        .ok_or(Failure::Unpaired)?;

    let control = within(2.5, TcpStream::connect((ADDRESS, port))).await?;
    let mut client = RemotePairingClient::new(RpPairingSocket::new(control), HOST_NAME);
    within(4.0, client.attempt_pair_verify()).await?;
    within(6.0, client.validate_pairing(&mut pairing)).await?;
    let port = within(5.0, client.create_tcp_listener()).await?;

    let stream = within(2.5, TcpStream::connect((ADDRESS, port))).await?;
    let tunnel = within(
        6.0,
        connect_tls_psk_tunnel_native(stream, client.encryption_key()),
    )
    .await?;
    let info = tunnel.info.clone();
    let ours = info.client_address.parse().map_err(|_| Failure::Lost)?;
    let theirs = info.server_address.parse().map_err(|_| Failure::Lost)?;
    let mut adapter = Adapter::new(Box::new(tunnel.into_inner()), ours, theirs);
    adapter.set_mss(usize::from(info.mtu).saturating_sub(60));
    let mut handle = adapter.to_async_handle();

    let stream = within(3.0, handle.connect(info.server_rsd_port)).await?;
    let handshake = within(3.0, RsdHandshake::new(stream)).await?;
    Ok(Transport { handle, handshake })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_interruption_stops_only_what_is_running() {
        let phone = Phone::new().unwrap();
        let limit = Duration::from_secs(5);
        std::thread::scope(|scope| {
            let running = scope.spawn(|| phone.search(limit, std::future::pending::<Result<()>>()));
            while phone.interrupts.receiver_count() == 0 {
                std::thread::yield_now();
            }
            phone.interrupt();
            assert_eq!(running.join().unwrap(), Err(Failure::Interrupted));
        });
        assert_eq!(phone.search(limit, async { Ok(1) }), Ok(1));
    }

    #[test]
    fn nothing_reaches_a_phone_that_is_not_connected() {
        let phone = Phone::new().unwrap();
        let result = phone.run(Duration::from_secs(1), async |_: &mut Link, _| Ok(()));
        assert_eq!(result, Err(Failure::Lost));
    }
}
