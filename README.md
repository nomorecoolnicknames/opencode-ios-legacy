# OpenCode iOS Legacy

A chat-first coding agent for armv7 iPads and iPhones on iOS 6 and 9. Describe a UIKit app, review the agent's changes and build an IPA on the device.

**[Download 0.1.1](https://github.com/nomorecoolnicknames/opencode-ios-legacy/releases/tag/ios-legacy-v0.1.1)** · [Русская инструкция](packages/ios9/README.md) · [Watch the agent](packages/ios9/Docs/brighton/OpenCode-agent-ios6.mp4) · [See the app run](packages/ios9/Docs/brighton/OpenCode-brighton.mp4)

<p align="center">
  <img src="packages/ios9/Docs/brighton/clean-first-session.png" width="31%" alt="OpenCode conversation and model picker on iOS 6">
  <img src="packages/ios9/Docs/brighton/clean-approval.png" width="31%" alt="An edit awaiting confirmation with the diff collapsed">
  <img src="packages/ios9/Docs/brighton/clean-build-verified.png" width="31%" alt="The agent's edits saved and an IPA ready for export">
</p>

The screenshots show the iOS 6 app running in [Brighton](https://github.com/sqmrak/brighton). The interface is currently in Russian. You can prompt the model in other languages.

This is an independent community fork of [OpenCode](https://github.com/anomalyco/opencode). It has no affiliation with the OpenCode team, who do not build or maintain this port.

## What runs where

The device runs the OpenCode SDK agent loop using QuickJS-NG. It stores conversations, projects and previous file versions locally. **Plan** can inspect files. **Build** can also propose edits and invoke the compiler. Every file change needs approval. Tap the filename to expand a diff. Installation requires separate confirmation.

The model runs at your chosen provider or on a compatible inference server. The app talks to it directly. You can use the client without running an OpenCode server on a computer. Build mode sends the selected file up to 12,000 characters, conversation context and tool results to the model. Keep secrets out of projects.

## Installation

| Target | Client | Verification |
| --- | --- | --- |
| iOS 6.1.6 | [DEB](https://github.com/nomorecoolnicknames/opencode-ios-legacy/releases/download/ios-legacy-v0.1.1/OpenCode-iOS-Legacy-0.1.1-iOS6-armv7.deb) · [IPA](https://github.com/nomorecoolnicknames/opencode-ios-legacy/releases/download/ios-legacy-v0.1.1/OpenCode-iOS-Legacy-0.1.1-iOS6-armv7.ipa) | Tested in Brighton on an emulated iPod touch 4 |
| iOS 9 | [DEB](https://github.com/nomorecoolnicknames/opencode-ios-legacy/releases/download/ios-legacy-v0.1.1/OpenCode-iOS-Legacy-0.1.1-iOS9-armv7.deb) · [IPA](https://github.com/nomorecoolnicknames/opencode-ios-legacy/releases/download/ios-legacy-v0.1.1/OpenCode-iOS-Legacy-0.1.1-iOS9-armv7.ipa) | Built and checked. Physical iPad testing is pending |

1. Pick one client format. For on-device compilation, use the DEB on a development device that permits child processes. A sandboxed IPA can lack access to build tools. These packages use developer signatures and require a compatible installation environment.
2. Install a matching armv7 compiler, SDK and signing tool. The [toolchain helper](packages/ios9/Tools/toolchain.py) builds a separate local package from your own SDK. **Apple SDK files and firmware are excluded from releases.**
3. Open **OC Build** on iOS 6 or **OpenCode** on iOS 9. Check **… → Среда разработки**. Tap the model below the prompt to configure a provider or choose **Свой API** for a compatible endpoint. Free-model access depends on provider limits. The client never switches to a paid model automatically.
4. Ask the agent to change the starter counter, approve the proposal and check the build status. **Экспорт IPA** opens the share sheet. Direct launch needs an existing compatible `appinst` installation.

The [recorded run](packages/ios9/Docs/brighton/README.md) used Qwen3-1.7B on Linux for inference. The guest compiled and signed the app. Brighton installed the resulting IPA, and the counter went from 0 to 5 to 10. The free DeepSeek endpoint returned HTTP 429 during testing.

## Build from source

The mobile code lives in [packages/ios9](packages/ios9). The rest of the repository retains the upstream monorepo. The port reuses its [AI SDK](packages/ai) and model catalog. Projects currently target Objective-C and C with UIKit, Foundation, CoreGraphics and QuartzCore.

On Linux x86-64, use Theos with iPhoneOS 10.3 SDK, Node 24, npm, a host C compiler, Python 3, dpkg-deb, curl, tar, CMake and Ninja. Use an executable build directory.

```sh
cd packages/ios9
export THEOS="$HOME/theos"
export JOBS=2
export FINALPACKAGE=1
Tools/build.sh
python3 Tools/build6.py
```

The client packages land in `packages/` and `packages/ios6/` relative to the mobile directory. For a local compiler package, choose one target below. The helper needs the full iPhoneOS 9.3 SDK, including the UIFoundation and liblaunch stubs. It checks pinned SHA-256 digests before extracting archived developer packages. You can supply an offline directory via `--cache` instead of `--fetch`.

```sh
python3 Tools/toolchain.py 6 --fetch --out packages/tools
python3 Tools/toolchain.py 9 --fetch --out packages/tools
```

[Device and build notes](packages/ios9/README.md) · [Brighton setup and evidence](packages/ios9/Docs/brighton/README.md) · [Upstream README](https://github.com/anomalyco/opencode/blob/ccc677e3ffc5d03e7ae2c90d35320df7d9f48a44/README.md)

## License

[MIT](LICENSE). Third-party components retain their own licenses. See [QuickJS-NG](packages/ios9/Vendor/README.md) and the bundled dependency notices in the client packages.
