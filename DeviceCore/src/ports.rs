use crate::{
    failure::{Failure, Result},
    phone::{ADDRESS, HOST_NAME},
};
use idevice::remote_pairing::{RemotePairingClient, RpPairingSocket};
use std::{io::ErrorKind, time::Duration};
use tokio::{net::TcpStream, task::JoinSet, time::timeout};

const PARALLEL_PROBES: usize = 32;

enum Probe {
    Found(u16),
    Other,
    OutOfSockets(u16),
}

pub async fn find_pairing_service() -> Result<u16> {
    let mut waiting: Vec<u16> = (49152..=u16::MAX).rev().collect();
    let mut probes = JoinSet::new();
    let mut width = PARALLEL_PROBES;
    loop {
        while probes.len() < width
            && let Some(port) = waiting.pop()
        {
            probes.spawn(probe(port));
        }
        match probes.join_next().await {
            None => return Err(Failure::Refused),
            Some(Ok(Probe::Found(port))) => return Ok(port),
            Some(Ok(Probe::OutOfSockets(port))) => {
                waiting.push(port);
                width = (width / 2).max(4);
                tokio::time::sleep(Duration::from_millis(20)).await;
            }
            Some(_) => {}
        }
    }
}

async fn probe(port: u16) -> Probe {
    let dial = timeout(
        Duration::from_millis(1200),
        TcpStream::connect((ADDRESS, port)),
    );
    let stream = match dial.await {
        Ok(Ok(stream)) => stream,
        Ok(Err(error)) if error.kind() == ErrorKind::ConnectionRefused => return Probe::Other,
        Ok(Err(_)) => return Probe::OutOfSockets(port),
        Err(_) => return Probe::Other,
    };
    let mut client = RemotePairingClient::new(RpPairingSocket::new(stream), HOST_NAME);
    match timeout(Duration::from_millis(2500), client.attempt_pair_verify()).await {
        Ok(Ok(_)) => Probe::Found(port),
        _ => Probe::Other,
    }
}
