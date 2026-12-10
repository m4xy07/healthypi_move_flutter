# Move Experience iPhone build

Paste the following prompt into Codex on the Mac that has Xcode and access to your Apple Developer team.

> Build the Move Experience iPhone companion from `https://github.com/m4xy07/healthypi_move_flutter`, branch `move-experience`. The corresponding firmware is in `https://github.com/m4xy07/healthypi-move-fw`, branch `move-experience`. The Windows work completed the watch face gallery and BLE integration. Use the branch as the source and review the existing changes before editing.
>
> Install or select Flutter 3.44.0 and compatible Xcode and CocoaPods. Run `flutter doctor -v`, then `flutter pub get`. Open `ios/Runner.xcworkspace`. The Runner target currently requires iOS 18. Select my Apple Developer team for Debug, Profile and Release, and set its bundle identifier to an ID owned by my team. A separate identifier such as `com.m4xy07.moveexperience` lets it install alongside the vendor app and starts with its own local database. Set its home-screen name to Move Experience if it shares the phone with the vendor app. Use Xcode-managed signing and the team’s existing credential store. Keep signing credentials out of source control and chat.
>
> First install and run on my connected physical iPhone, such as with `flutter run --release --dart-define=STORE_UPDATE_CHECKS=false -d <iphone-device-id>`. Verify Bluetooth permission, discovery and pairing, syncing real readings, returning to the app and reconnecting, and Live stopping when switching tabs. My Move was updated from Windows and reports Move Experience 3.1.1. Apply Orbit and Pulse from **Device → Watch faces**, verify the real watch changes, and check the choice after reboot. Verify the four AOD modes and both brightness choices on the watch itself. If a spare watch still runs stock firmware, use that watch to check the gallery's preview and update-required message.
>
> If I want TestFlight, reuse my team's own App Store Connect app record or create one for the chosen bundle identifier with my authorization. Use Store Update Checks off for this internal build. Pick a build number greater than any uploaded build for the app and build an archive with `flutter build ipa --release --build-name=3.0.9 --build-number=<next-number> --dart-define=STORE_UPDATE_CHECKS=false`. Open the archive in Xcode Organizer, validate it, upload it to App Store Connect, and add the processed build to my internal TestFlight group. Handle any Apple account confirmation with me. Report the actual result of the install and any device tests you could complete.

The fork's existing GitHub iOS workflow uses the vendor bundle ID and needs signing secrets. The fork has no configured signing secrets. The real watch and physical iPhone are needed to validate CoreBluetooth behavior.

[Flutter iOS setup](https://docs.flutter.dev/platform-integration/ios/setup) · [Apple TestFlight upload workflow](https://help.apple.com/xcode/mac/current/en.lproj/dev2539d985f.html)
