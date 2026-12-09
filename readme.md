# iOS 16.6.1 on iPhone 7 and 7 Plus

A port of iOS 16 to both sizes of the iPhone 7, which Apple only supported up to iOS 15, despite supporting the iPad 6 and 7 with the identical A10 SOC until iOS 17 and 18, respectively.

![iPhone 7 Plus with iOS 16 home screen](.photos/PXL_20261209_005121181.jpg) ![iPhone 7 plus with iOS 16 "about" page](.photos/PXL_20261209_005138843.jpg)

## Supported devices

| Model | Board | Name |
|-------|-------|------|
| iPhone9,3 | D101 | iPhone 7 with Intel Modem |
| iPhone9,1 | D10 | iPhone 7 with Qualcomm Modem |
| iPhone9,4 | D111 | iPhone 7 Plus with Intel Modem |
| iPhone9,2 | D11 | iPhone 7 Plus with Qualcomm Modem |

## What you need

- iPhone 7 or 7 Plus with **iOS 15.8.8**, set up and activated, **no passcode**
- **macOS 12 (Monterey) or newer** (Intel or Apple Silicon with Rosetta)
- About 60 GB of free disk space on the Mac for iOS downloads, extraction and staging

## Usage

Clone the repo or download as zip, double-click `run.tool`¹, and follow the prompts. The script will download dependencies, boot an SSH ramdisk, non-destructively retrieve info and stage the files before prompting to start the restore process. It can optionally remove the iOS 15 system volume to save space.

After installing, reopen `run.tool` to tether-boot the device; keep the folder in a safe place for future usage.

¹ If blocked by a Gatekeeper prompt, `cd` to the folder and type `./run.tool` instead, or run `xattr -cr <the folder>` and try again.

## Known issues

- **Activation**: The iPhone must be activated under iOS 15, and "Erase All Content and Settings" will render it unusable. Also, enabling "Find My iPhone" under iOS 16 may not consistently Activation Lock the device if it's later restored to iOS 15.
- **Lightning EarPods Mic**: Non-functional. The internal mic and those on Bluetooth headsets or AirPods work, however.
- **Calls**: While cellular works, call functionality seems to be intermittent. On some devices, calls may end immediately; on others, there is partial functionality but speaker or mic don't work as expected.

As far as we know, all other functionality is present, including but not limited to display/touch, audio, cameras (including 2x and Portrait mode on the Plus model), wifi, cellular, Bluetooth, home button/Touch ID, and Apple ID/App Store/iMessage.

A passcode can be safely set after installing iOS 16.

## How it works

This project combines files from a number of sources:

- **iOS 16.6.1 for iPad 7**: base kernelcache, selected dyld cache binaries (`AGXMetalA10` plus compatibility shim, `H9ISP.mediacapture`, `H9ISPServices`, `HDR.videoprocessor`), AVE firmware
- **iOS 16.6.1 for iPhone 8, 8 Plus** (used for 7 and 7 Plus respectively): base filesystem, cryptexes, additional display kexts (`AppleChestnutDisplayPMU`, `ApplePinotLCD`), speaker kexts (`AppleCS35L26Amp`, `AppleAD81006`), proximity sensor kext (`AppleProxDriver`)
- **iOS 15.8.8 for iPhone 7, 7 Plus**: power management kexts (`AppleD2333PMU`, `AppleSN2400Charger`), audio/haptics kexts (`AppleVirtualMCA`, `AppleCS42L71Audio`, `AppleMaggieARCAudio`, `AppleHIDTransportUART`), iBoot (patched), device tree (patched), multitouch firmware, wifi firmware, camera property lists (patched), audio plug-in, audio tunings, thermal monitor configs (patched)
- **iOS 16.6.1 for iPad Pro 2**: baseband kexts (`IOBorealisOwl`, `AppleBasebandN71`, `AppleBasebandPCIMAVControl`, `AppleBasebandPCIMAVPDP`), SEP firmware (patched)

Custom tooling was developed to transfer kernel drivers between kernelcaches, extract libraries from the dyld cache, and unpack/patch/repack SEP firmware. (Currently, the output artifacts are shipped rather than the tools.)

While AI was used to write the tooling, this is **not** a decompilation or reimplementation project. All files installed on the iPhone 7 are assembled from official Apple firmware, with the exception of a small Metal shim and some rebuilt plists.

## Credits

- [asdfugil (Nick Chan)](https://github.com/asdfugil): original iPad 6 iPadOS 18 install guide and tooling (`openra1n`, `iBootpatch2`, etc.)
- [verygenericname (Nathan)](https://github.com/verygenericname): [`SSHRD_Script`](https://github.com/verygenericname/SSHRD_Script)
- [khanhduytran0 (Duy Tran)](https://github.com/khanhduytran0): [devicetree_parse](https://github.com/khanhduytran0/devicetree-parse)
- [palera1n Team](https://palera.in), [checkra1n Team](https://checkra.in): palera1n, pongoOS, pongoterm, KPF, etc.
- [turdus merula Team](https://sep.lol): `sep_racer`
- [crystall1nedev (Aeva Isabella Luna)](https://github.com/crystall1nedev): [SSV fork of iBootpatch2](https://github.com/crystall1nedev/ipad6-ipados18/tree/ssv-patch), SEP tips
- [xerub](https://github.com/xerub): [LZVN](https://github.com/xerub/LZVN)
