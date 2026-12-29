# fast_palette example

The example loads a bundled JPEG, displays its main colors and builds a Material theme from the palette. The displayed time includes loading the asset and extracting the palette on the device.

From the example directory, run

```sh
flutter pub get
flutter run
```

To test the bundled JPEG and PNG variants on a connected device, run `flutter test integration_test/device_test.dart`. See the [benchmark guide](https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md) for the release comparison and raw samples.
