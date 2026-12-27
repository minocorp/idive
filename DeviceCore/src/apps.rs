use crate::{
    failure::{Failure, Result},
    phone::{Link, Phone},
};
use idevice::{
    RsdService,
    core_device::{AppServiceClient, CoreDeviceServiceClient},
};
use plist::{Dictionary, Value};
use serde_json::json;
use std::time::Duration;

type Apps = AppServiceClient<Box<dyn idevice::ReadWrite>>;

pub fn list(phone: &Phone) -> Result<String> {
    phone.run(Duration::from_secs(8), async |link: &mut Link, _| {
        let mut service: Apps = link.transport.service().await?;
        let apps = service.list_apps(false, true, false, false, true).await?;
        let apps: Vec<_> = apps
            .into_iter()
            .filter(|app| !app.name.is_empty())
            .map(|app| json!({ "id": app.bundle_identifier, "name": app.name }))
            .collect();
        Ok(json!(apps).to_string())
    })
}

pub fn open(phone: &Phone, bundle_id: &str, url: Option<&str>) -> Result<()> {
    let request = launch_request(bundle_id, url)?;
    phone.run(Duration::from_secs(6), async move |link: &mut Link, _| {
        let transport = &mut link.transport;
        let name = Apps::rsd_service_name();
        let port = transport
            .handshake
            .services
            .get(name.as_ref())
            .ok_or(Failure::Lost)?
            .port;
        let stream = transport.handle.connect(port).await?;
        let mut service = CoreDeviceServiceClient::new(stream).await?;
        let reply = service
            .invoke_with_plist("com.apple.coredevice.feature.launchapplication", request)
            .await?;
        reply
            .as_dictionary()
            .filter(|reply| reply.contains_key("processToken"))
            .map(|_| ())
            .ok_or(Failure::Invalid)
    })
}

fn launch_request(bundle_id: &str, url: Option<&str>) -> Result<Dictionary> {
    let mut platform_options = Vec::new();
    Value::Dictionary(Dictionary::new())
        .to_writer_xml(&mut platform_options)
        .map_err(|_| Failure::Invalid)?;
    let mut options = dictionary([
        ("arguments", Value::Array(vec![])),
        ("environmentVariables", dictionary([]).into()),
        ("standardIOUsesPseudoterminals", true.into()),
        ("startStopped", false.into()),
        ("terminateExisting", false.into()),
        ("user", dictionary([("active", true.into())]).into()),
        ("platformSpecificOptions", Value::Data(platform_options)),
    ]);
    if let Some(url) = url {
        options.insert(
            "payloadURL".into(),
            dictionary([("relative", url.into())]).into(),
        );
    }
    let bundle = dictionary([("_0", bundle_id.into())]);
    Ok(dictionary([
        (
            "applicationSpecifier",
            dictionary([("bundleIdentifier", bundle.into())]).into(),
        ),
        ("options", options.into()),
        ("standardIOIdentifiers", dictionary([]).into()),
    ]))
}

fn dictionary<const N: usize>(entries: [(&str, Value); N]) -> Dictionary {
    entries
        .into_iter()
        .map(|(key, value)| (key.to_owned(), value))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn options(url: Option<&str>) -> Dictionary {
        launch_request("com.apple.Maps", url).unwrap()["options"]
            .as_dictionary()
            .unwrap()
            .clone()
    }

    #[test]
    fn an_address_is_passed_along_only_when_given() {
        assert!(!options(None).contains_key("payloadURL"));
        let payload = &options(Some("maps://?q=Seoul"))["payloadURL"];
        assert_eq!(
            payload.as_dictionary().unwrap()["relative"].as_string(),
            Some("maps://?q=Seoul")
        );
    }
}
