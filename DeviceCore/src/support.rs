use crate::{
    failure::{Failure, Result},
    phone::{Link, Phone, Touch, Transport},
};
use idevice::{
    ReadWrite, RemoteXpcClient, RsdService,
    core_device::AppServiceClient,
    cryptexd::{CLIENT_VERSION, Cryptex1Assets, CryptexInstallRequest, CryptexdClient},
    mobile_image_mounter::ImageMounter,
    tss::{TSSRequest, select_cryptex_build_identity},
    xpc::{Dictionary as XpcDictionary, XPCObject},
};
use plist::{Dictionary, Value};
use sha2::{Digest, Sha256, Sha384};
use std::{fs, path::Path, time::Duration};

type Cryptexes = CryptexdClient<Box<dyn ReadWrite>>;

const IMAGE_ID: &str = "com.apple.MobileAsset.DDI";
const MANIFEST_SHA256: &str = "82dfaea6380c3c4e4c9f2d367b0f8524d3ccf3669ad5ce7d4a4f84b9daed61cb";
const COMPONENTS: [(&str, &str); 4] = [
    ("Cryptex1,GenericDmg", "Image.dmg"),
    ("Cryptex1,GenericTrustCache", "Image.dmg.trustcache"),
    ("Cryptex1,CryptexInfoPlist", "Image.dmg.cryptex_info"),
    ("Cryptex1,GenericVolume", "Image.dmg.root_hash"),
];
const TICKET_REQUEST_KEYS: [&str; 16] = [
    "@HostPlatformInfo",
    "@VersionInfo",
    "@UUID",
    "@Cryptex1,Ticket",
    "Cryptex1,ChipID",
    "Cryptex1,ProductClass",
    "Cryptex1,Type",
    "Cryptex1,SubType",
    "Cryptex1,UseProductClass",
    "Cryptex1,NonceDomain",
    "Cryptex1,Version",
    "Cryptex1,PreauthorizationVersion",
    "Cryptex1,Nonce",
    "Cryptex1,ProductionMode",
    "Cryptex1,UDID",
    "Cryptex1,UniqueTagList",
];

pub fn is_active(phone: &Phone) -> Result<bool> {
    phone.run(Duration::from_secs(1), async |link: &mut Link, _| {
        Ok(link.transport.offers::<Touch>()
            && link
                .transport
                .offers::<AppServiceClient<Box<dyn ReadWrite>>>())
    })
}

/// The request to have Apple sign the image for this iPhone, or nothing if it is installed.
pub fn ticket_request(phone: &Phone, directory: &Path) -> Result<Option<Vec<u8>>> {
    phone.run(Duration::from_secs(20), async |link: &mut Link, _| {
        let transport = &mut link.transport;
        if is_installed(transport).await? {
            return Ok(None);
        }
        let mut mounter: ImageMounter = transport.service().await?;
        if !mounter.query_developer_mode_status().await? {
            return Err(Failure::DeveloperModeOff);
        }
        let assets = load_assets(directory).ok_or(Failure::Invalid)?;
        let domain = assets.nonce_domain().map_err(|_| Failure::Invalid)?;
        let chip = transport
            .service::<Cryptexes>()
            .await?
            .read_personalization_identifiers()
            .await?;
        let nonce = transport
            .service::<Cryptexes>()
            .await?
            .cryptex_nonce(domain)
            .await?;
        signing_request(&assets.build_identity, &chip, &nonce)
            .map(Some)
            .ok_or(Failure::Invalid)
    })
}

pub fn install(phone: &Phone, directory: &Path, ticket: &[u8]) -> Result<()> {
    phone.run(Duration::from_secs(90), async |link: &mut Link, _| {
        let assets = load_assets(directory).ok_or(Failure::Invalid)?;
        let properties = assets.cryptex1_properties().map_err(|_| Failure::Invalid)?;
        let request = CryptexInstallRequest::new(
            assets.image,
            assets.trustcache,
            ticket.to_vec(),
            assets.info,
            assets.volumehash,
            properties,
        );
        send(&mut link.transport, &request).await?;
        if is_installed(&mut link.transport).await? {
            Ok(())
        } else {
            Err(Failure::Invalid)
        }
    })
}

async fn is_installed(transport: &mut Transport) -> Result<bool> {
    let reply = transport
        .service::<Cryptexes>()
        .await?
        .invoke("copy-installed", XpcDictionary::new())
        .await?
        .ok_or(Failure::Lost)?;
    let images = reply
        .as_dictionary()
        .and_then(|reply| reply.get("remote-cryptex-array")?.as_array())
        .ok_or(Failure::Lost)?;
    Ok(images.iter().any(|image| {
        image
            .as_dictionary()
            .and_then(|image| image.get("remote-cryptex-identifier")?.as_string())
            == Some(IMAGE_ID)
    }))
}

fn load_assets(directory: &Path) -> Option<Cryptex1Assets> {
    let manifest = fs::read(directory.join("BuildManifest.plist")).ok()?;
    if format!("{:x}", Sha256::digest(&manifest)) != MANIFEST_SHA256 {
        return None;
    }
    let manifest: Dictionary = plist::from_bytes(&manifest).ok()?;
    let identity = select_cryptex_build_identity(&manifest).ok()?;
    let entries = identity.get("Manifest")?.as_dictionary()?;
    let mut parts = Vec::new();
    for (key, name) in COMPONENTS {
        let digest = entries
            .get(key)?
            .as_dictionary()?
            .get("Digest")?
            .as_data()?;
        let bytes = fs::read(directory.join(name)).ok()?;
        if Sha384::digest(&bytes).as_slice() != digest {
            return None;
        }
        parts.push(bytes);
    }
    let [image, trust_cache, info, root_hash]: [Vec<u8>; 4] = parts.try_into().ok()?;
    Some(Cryptex1Assets::from_parts(
        image,
        trust_cache,
        info,
        root_hash,
        identity.clone(),
    ))
}

fn signing_request(identity: &Dictionary, chip: &Dictionary, nonce: &[u8]) -> Option<Vec<u8>> {
    let mut request = TSSRequest::new();
    request.add_cryptex1_tags(identity, chip, nonce).ok()?;
    let personalized = identity
        .get("Manifest")?
        .as_dictionary()?
        .iter()
        .filter(|(key, entry)| key.starts_with("Cryptex1,") && is_personalized(entry))
        .map(|(key, _)| key.as_str());
    let mut fields = Dictionary::new();
    for key in TICKET_REQUEST_KEYS.into_iter().chain(personalized) {
        fields.insert(key.to_owned(), request.remove(key)?);
    }
    let mut xml = Vec::new();
    Value::Dictionary(fields).to_writer_xml(&mut xml).ok()?;
    Some(xml)
}

fn is_personalized(entry: &Value) -> bool {
    entry
        .as_dictionary()
        .and_then(|entry| {
            entry
                .get("Info")?
                .as_dictionary()?
                .get("Personalize")?
                .as_boolean()
        })
        .unwrap_or(false)
}

async fn send(transport: &mut Transport, request: &CryptexInstallRequest) -> Result<()> {
    let files = [
        ("image", &request.image),
        ("trustcache", &request.trustcache),
        ("im4m", &request.im4m),
        ("info", &request.info),
        ("volumehash", &request.volumehash),
    ];
    let mut arguments = XpcDictionary::new();
    arguments.insert("auth".into(), XPCObject::UInt64(request.auth));
    arguments.insert("client-version".into(), XPCObject::UInt64(CLIENT_VERSION));
    arguments.insert(
        "cryptex1-properties".into(),
        XPCObject::Dictionary(request.cryptex1_properties.clone()),
    );
    arguments.insert(
        "image-type-index".into(),
        XPCObject::Int64(request.image_type_index),
    );
    arguments.insert(
        "nonce-persistence".into(),
        XPCObject::UInt64(request.nonce_persistence),
    );
    arguments.insert("persistence".into(), XPCObject::UInt64(request.persistence));
    for (id, (name, bytes)) in (1..).zip(files) {
        let mut size = XpcDictionary::new();
        size.insert("s".into(), XPCObject::UInt64(bytes.len() as u64));
        arguments.insert(
            name.into(),
            XPCObject::FileTransfer {
                msg_id: id,
                data: Box::new(XPCObject::Dictionary(size)),
            },
        );
    }
    let mut message = XpcDictionary::new();
    message.insert("routine".into(), XPCObject::String("install".into()));
    message.insert("argv".into(), XPCObject::Dictionary(arguments));

    let name = Cryptexes::rsd_service_name();
    let port = transport
        .handshake
        .services
        .get(name.as_ref())
        .ok_or(Failure::Lost)?
        .port;
    let stream = transport.handle.connect(port).await?;
    let mut client = RemoteXpcClient::new(stream).await?;
    client.do_handshake().await?;
    client.send_object(message, true).await?;
    for (id, (_, bytes)) in (1..).zip(files) {
        client.send_file_transfer(id, bytes).await?;
    }
    let reply = client.recv().await?;
    let accepted = reply.as_dictionary().is_some_and(|reply| {
        !reply.contains_key("cferr")
            && reply.get("error").and_then(Value::as_signed_integer) == Some(0)
    });
    if accepted {
        Ok(())
    } else {
        Err(Failure::Invalid)
    }
}
