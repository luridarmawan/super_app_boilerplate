.PHONY: clean doctor analyze run apk apk-run install build ipa \
	shorebird-release-android shorebird-release-ios \
	shorebird-patch-android shorebird-patch-ios

# Serial perangkat untuk `make apk RUN=1` / `make install` bila ada lebih dari satu HP.
DEVICE ?=
INSTALL_ARGS = $(if $(DEVICE),-s $(DEVICE),)

# Argumen tambahan untuk perintah Shorebird, mis. SHOREBIRD_ARGS="--artifact apk"
SHOREBIRD_ARGS ?=

clean:
	flutter clean

doctor:
	flutter doctor

analyze:
	flutter analyze

run:
	flutter run

apk:
	flutter clean
	flutter pub get
	dart run tool/build_release.dart apk --analyze-size --target-platform=android-arm64
ifdef RUN
	dart run tool/install_apk.dart $(INSTALL_ARGS)
endif

# Build APK release lalu langsung pasang dan jalankan di HP (sama dengan `make apk RUN=1`).
apk-run:
	$(MAKE) apk RUN=1 DEVICE=$(DEVICE)

# Pasang dan jalankan APK hasil build terakhir tanpa build ulang.
install:
	dart run tool/install_apk.dart $(INSTALL_ARGS)

build:
	flutter clean
	flutter pub get
	dart run tool/add_version.dart
	dart run tool/build_release.dart appbundle --release

ipa:
	flutter clean
	flutter pub get
	dart run tool/build_release.dart ipa --release

# Shorebird Code Push (opt-in — lihat docs/Shorebird.md)
# Release Android menaikkan build number (sama seperti `make build`).
shorebird-release-android:
	flutter clean
	flutter pub get
	dart run tool/add_version.dart
	dart run tool/build_release.dart --shorebird release android $(SHOREBIRD_ARGS)

# Release iOS memakai versi saat ini (sama seperti `make ipa`).
# Jalankan `dart run tool/add_version.dart` terlebih dahulu bila merilis iOS secara terpisah.
shorebird-release-ios:
	flutter clean
	flutter pub get
	dart run tool/build_release.dart --shorebird release ios $(SHOREBIRD_ARGS)

# Patch OTA harus memakai version+build number yang sama dengan release (tanpa add_version.dart).
shorebird-patch-android:
	flutter pub get
	dart run tool/build_release.dart --shorebird patch android $(SHOREBIRD_ARGS)

shorebird-patch-ios:
	flutter pub get
	dart run tool/build_release.dart --shorebird patch ios $(SHOREBIRD_ARGS)
