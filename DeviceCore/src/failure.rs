use idevice::{IdeviceError, remote_pairing::errors::RemotePairingError};
use std::io::ErrorKind;

pub type Result<T> = std::result::Result<T, Failure>;

#[repr(i32)]
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Failure {
    Lost = 1,
    Interrupted = 2,
    TimedOut = 3,
    Refused = 4,
    Unpaired = 5,
    Locked = 6,
    DeveloperModeOff = 7,
    Invalid = 8,
}

impl From<std::io::Error> for Failure {
    fn from(error: std::io::Error) -> Self {
        match error.kind() {
            ErrorKind::ConnectionRefused => Self::Refused,
            ErrorKind::TimedOut => Self::TimedOut,
            _ => Self::Lost,
        }
    }
}

impl From<IdeviceError> for Failure {
    fn from(error: IdeviceError) -> Self {
        match error {
            IdeviceError::Socket(error) => error.into(),
            IdeviceError::Timeout => Self::TimedOut,
            IdeviceError::DeviceLocked => Self::Locked,
            IdeviceError::DeveloperModeNotEnabled => Self::DeveloperModeOff,
            IdeviceError::InvalidHostID
            | IdeviceError::RemotePairing(
                RemotePairingError::PairVerifyFailed
                | RemotePairingError::PairingRejected(_)
                | RemotePairingError::SrpAuthFailed,
            ) => Self::Unpaired,
            _ => Self::Lost,
        }
    }
}
