use crate::{
    failure::{Failure, Result},
    phone::HOST_NAME,
};
use idevice::remote_pairing::{PairableHost, PairableHostInfo, RpPairingFile, RpPairingSocket};
use std::{os::fd::BorrowedFd, time::Duration};

const HOST_MODEL: &str = "Mac17,7";

pub struct Host {
    file: RpPairingFile,
    info: PairableHostInfo,
}

impl Host {
    pub fn new() -> Self {
        let mut info = PairableHostInfo::generate(HOST_NAME, HOST_MODEL);
        info.allows_pinless_pairing = true;
        Self {
            file: RpPairingFile::generate(HOST_NAME),
            info,
        }
    }

    pub fn advertisement(&self) -> String {
        let name = self.file.identifier();
        let records: serde_json::Map<_, _> = self
            .info
            .mdns_txt_records(name)
            .into_iter()
            .map(|(key, value)| (key.to_string(), value.into()))
            .collect();
        serde_json::json!({ "name": name, "records": records }).to_string()
    }

    pub fn accept(mut self, socket: i32) -> Result<Vec<u8>> {
        if socket < 0 {
            return Err(Failure::Invalid);
        }
        let socket = unsafe { BorrowedFd::borrow_raw(socket) }.try_clone_to_owned()?;
        let stream = std::net::TcpStream::from(socket);
        stream.set_nonblocking(true)?;
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()?;
        runtime.block_on(async {
            let stream = tokio::net::TcpStream::from_std(stream)?;
            let mut host = PairableHost::new(RpPairingSocket::new_device(stream), self.info);
            tokio::time::timeout(
                Duration::from_secs(75),
                host.accept(&mut self.file, |_| async {}),
            )
            .await
            .map_err(|_| Failure::TimedOut)??;
            Ok::<_, Failure>(())
        })?;
        Ok(self.file.to_bytes())
    }
}
