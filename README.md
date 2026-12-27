# iDive

Tell your iPhone what to do and watch it happen, in any app.

iDive runs on the iPhone it controls. It pairs with it the way a Mac would, sees the screen, and taps and types for you. You choose the AI: Claude or Gemini with your own key, or Skydive with a ChatGPT plan.

## Build

You need Xcode 27.3 and [mise](https://mise.jdx.dev), which installs everything else.

```sh
mise run test                      # every check
IPHONE=<device ID> mise run install # build and install on a connected iPhone
CLAUDE_KEY=… GEMINI_KEY=… mise run trials # real requests in Korean, on a simulator
```

## Release

1. In a pull request, raise `MARKETING_VERSION` in `iOS/project.yml`.
2. Once it is merged, tag `main` with that version: `git tag v1.1.0 && git push origin v1.1.0`.

The `Release` workflow then archives iDive, signs it and sends it to TestFlight. Each upload gets a build number from the time. Running the workflow by hand sends a build of `main`.

Its secrets live in the repository's `release` environment, and their originals in 1Password: `APPLE_API_*` is the App Store Connect key `idive-testflight`, `IOS_DISTRIBUTION_CERTIFICATE*` is the team's Apple Distribution certificate, and `IOS_*PROVISIONING_PROFILE` are the App Store profiles of the app and its two extensions. The certificate and the profiles expire on 2027-12-20; renew them together.

## How it fits together

| Folder | What it does |
|---|---|
| `DeviceCore` | Rust: the paired connection, touches, keys, screenshots, opening apps |
| `iOS/Route` | The local VPN that lets the iPhone reach its own controls |
| `iOS/App/Phone`, `iOS/App/Pairing` | `DeviceCore` in Swift, and the first pairing |
| `iOS/App/Pilots` | The AIs. `ModelPilot` flies with Claude or Gemini, `SkydivePilot` with Skydive |
| `iOS/App/Speech` | Hearing and speaking, on the iPhone itself |
| `iOS/App/Dive` | One conversation, from Start to Stop |
| `iOS/Widgets` | The Dynamic Island and the Control Center button |
| `iOS/Trials` | Requests that compare models on real apps |

To add a model, conform to `VisionModel` and add a case to `AI`.
