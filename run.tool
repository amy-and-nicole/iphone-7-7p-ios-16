#!/bin/zsh

set -e

cd "$(dirname "$0")"

deps_path="$PWD/deps"
artifacts_path="$PWD/artifacts"
boot_base="$PWD/boot"

rm -rf temp
mkdir temp
pushd temp

# MARK: utilities

function user_message
{
	echo "\e[35m$1\e[0m" >&2
}

function user_prompt_enter
{
	echo -n "\e[35m($1) \e[0m"
	read
}

function user_prompt_yes_no
{
	echo -n "\e[35m($1 y/n) \e[0m"
	read answer
	
	if [[ "$answer" == y || "$answer" == Y ]]
	then
		return 0
	fi
	
	return 1
}

function user_countdown
{
	for count in {$1..1}
	do
		user_message "$count..."
		sleep 1
	done
}

function user_dfu_helper
{
	while [[ "$(irecovery -q)" != *'MODE: DFU'* ]]
	do
		user_prompt_enter 'no dfu device found, enter for instructions'
		
		user_message 'get ready'
		user_countdown 3
		
		user_message 'hold \e[4mvolume down\e[24m + \e[4mpower\e[24m'
		user_countdown 10
		
		user_message 'release \e[4mpower\e[24m, keep holding \e[4mvolume down\e[24m'
		user_countdown 10
	done
}

function get_dfu_ecid
{
	irecovery -q | grep '^ECID:' | cut -d x -f 2 | sed 's/^0*//;y/abcdef/ABCDEF/'
}

function boot_ssh_ramdisk
{
	user_dfu_helper
	
	pushd SSHRD_Script
	./sshrd.sh 15.8.8
	./sshrd.sh boot
	popd
	
	sleep 15
	
	set +e
	killall iproxy
	set -e
	iproxy 2222 22 > /dev/null &
	
	sleep 5
}

function ios_ssh
{
	for retry in {1..5}
	do
		sshpass -p alpine ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -p 2222 root@localhost "$@" && return
		
		user_message "ssh command failed ($*), retrying"
		sleep 5
	done
	
	user_message 'giving up'
	exit 1
}

function ios_scp_to
{
	# -O is required on hosts that support it, but causes an error on those that don't
	
	scp 2>&1 | grep O > /dev/null && extra_args=-O
	
	for retry in {1..5}
	do
		sshpass -p alpine scp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -P 2222 $extra_args "$1" "root@localhost:/$2" && return
		
		user_message "scp command failed ($1 -> $2), retrying"
		sleep 5
	done
	
	user_message 'giving up'
	exit 1
}

# MARK: shared dependencies

function check_and_get_deps
{
	# TODO: our "artifacts/tools" are all universal, but SSHRD_Script has some intel binaries
	# once it's fixed, we can update the pinned commit hash and remove this check
	
	if [[ $(arch) == arm64 ]] && ! arch -x86_64 true
	then
		user_message 'please install rosetta and re-run the script'
		open -b com.apple.OAHSoftwareUpdateApp
		exit 1
	fi
	
	if [[ ! -e "$deps_path" ]]
	then
		user_prompt_enter 'missing shared dependencies, enter to re-fetch'
		
		mkdir "$deps_path"
		pushd "$deps_path"
		
		user_message 'fetching shared dependencies'
		
		curl -LfO 'https://updates.cdn-apple.com/2023SummerFCS/fullrestores/042-44571/B4A5346C-A13B-41EA-8F0D-B3379DABFE22/iPad_10.2_16.6.1_20G81_Restore.ipsw'
		
		curl -Lf 'https://github.com/verygenericname/SSHRD_Script/archive/d99ec4a19172b87d80fd9dea25eabf39291425a0.zip' | tar xf -
		mv SSHRD_Script-* SSHRD_Script
		curl -Lf 'https://github.com/verygenericname/sshtars/archive/9f9551a14a268148d920370635e9c1bce33bf49c.zip' | tar xf -
		mv sshtars-*/* SSHRD_Script/sshtars
		curl -Lf 'https://nightly.link/verygenericname/gaster/workflows/makefile/main/gaster-Darwin.zip' | tar xf - -C SSHRD_Script/Darwin
		
		curl -LfO 'https://github.com/asdfugil/ipad6-ipados18/releases/download/2025.11.17/Pongo.bin'
		curl -LfO 'https://github.com/asdfugil/ipad6-ipados18/releases/download/2025.11.17/ramdisk.dmg'
		curl -LfO 'https://github.com/asdfugil/ipad6-ipados18/releases/download/2025.11.17/checkra1n-kpf-pongo'
		curl -LfO 'https://github.com/asdfugil/ipad6-ipados18/releases/download/2025.11.17/binpack.dmg'
		curl -LfO 'https://sep.lol/files/releases/v1.0.4/046aaa68a518c270f3050363c4ce6e0eab0129797a8a0b711f1e9f526266970c47eb4b482298d620e9b8d6546f764fd3/sep_racer'
		curl -LfO 'https://github.com/palera1n/palera1n/releases/download/v2.4/palera1n-macos-universal'
		chmod +x palera1n-macos-universal
		
		popd
	fi
	
	xattr -cr "$artifacts_path/tools"
	
	cp -R "$deps_path/SSHRD_Script" .
	chmod -R +x SSHRD_Script
	
	cp "$deps_path/Pongo.bin" "$deps_path/sep_racer" "$deps_path/checkra1n-kpf-pongo" "$deps_path/ramdisk.dmg" "$deps_path/binpack.dmg" .
	
	path=($path '/usr/libexec' "$artifacts_path/tools" "$deps_path" "$PWD/SSHRD_Script/Darwin" )
}

# MARK: boot existing ios 16
# largely based on Nick Chan's ios 18 for ipad 6

function boot_device
{
	while
	do
		user_dfu_helper
		
		openra1n "$deps_path/Pongo.bin"
		sleep 5
		
		if [[ "$(irecovery -q)" != *'MODE: DFU'* ]]
		then
			user_message 'something went wrong with pwndfu, please retry'
			
			continue
		fi
		
		irecovery -f "$persistent_path/llb.img4"
		sleep 5
		
		if [[ "$(irecovery -q)" != *'MODE: DFU'* ]]
		then
			user_message 'something went wrong with yolodfu, please retry'
			
			irecovery -c 'setenv auto-boot true'
			irecovery -c saveenv
			
			continue
		fi
		
		break
	done
	
	palera1n-macos-universal -f -p -k Pongo.bin
	
	cp "$artifacts_path/custom_sep.im4p" .
	
	pongoterm <<< '/send sep_racer
modload
/send custom_sep.im4p
sep payload
sep sep_flag 0x12
sep pwn

/send checkra1n-kpf-pongo
modload
palera1n_flags 0x4000001

/send ramdisk.dmg
ramdisk

/send binpack.dmg
overlay

xargs -v wdt=-1 wlan.factory=1

xfb
bootx' 2>&1 | while read line
	do
		echo "$line"
		if [[ "$line" == *'[Disconnected]'* ]]
		then
			killall pongoterm
		fi
	done
}

# MARK: get info from ssh

function get_boot_info
{
	user_message 'copying ticket'
	
	ios_ssh cat /dev/disk1 > disk1.bin
	img4 -i disk1.bin -m im4m
	
	user_message 'mounting volumes'
	
	ios_ssh /sbin/mount_apfs disk0s1s5 /mnt5
	ios_ssh /sbin/mount_apfs disk0s1s6 /mnt6
	
	user_message 'checking unique file names'
	
	# that long hash; needed to construct preboot paths (kc, device tree..)
	
	preboot_folder="$(ios_ssh cat /mnt6/active)"
	if [[ -z "$preboot_folder" ]]
	then
		user_message 'failed to get preboot folder name'
		exit 1
	fi
	
	# needed to construct baseband symlink paths
	
	baseband_file_suffix="$(ios_ssh ls /mnt5/FactoryData/System/Library/Caches/com.apple.factorydata | grep -E '^bbcl-(00000060|009540E1)-' | cut -d - -f 3)"
	if [[ -z "$baseband_file_suffix" ]]
	then
		user_message 'failed to get baseband file suffix'
		exit 1
	fi
	
	user_message 'unmounting volumes'
	
	ios_ssh /sbin/umount /mnt5
	ios_ssh /sbin/umount /mnt6
	
	# rewritten device detection to avoid recovery step
	# needed to pick source ipsw and files to install, cryptex ticket path, etc
	
	function swap_8_hex_bytes
	{
		echo "${1:14:2}${1:12:2}${1:10:2}${1:8:2}${1:6:2}${1:4:2}${1:2:2}${1:0:2}"
	}
	
	function get_8_byte_property
	{
		swap_8_hex_bytes "$(img4 -i disk1.bin -q $1)" | sed 's/^0*//;y/abcdef/ABCDEF/'
	}
	
	bord="$(get_8_byte_property BORD)"
	case "$bord" in
		C)
			model=d101ap
			model_string='iPhone 7 with Intel Modem'
			size=7
			modem=ice
			;;
		8)
			model=d10ap
			model_string='iPhone 7 with Qualcomm Modem'
			size=7
			modem=mav
			;;
		E)
			model=d111ap
			model_string='iPhone 7 Plus with Intel Modem'
			size=7p
			modem=ice
			;;
		A)
			model=d11ap
			model_string='iPhone 7 Plus with Qualcomm Modem'
			size=7p
			modem=mav
			;;
		*)
			user_message "unhandled board id $bord"
			exit 1
	esac
	
	ecid="$(get_8_byte_property ECID)"
	if [[ -z "$ecid" ]]
	then
		user_message 'failed to get ecid'
		exit 1
	fi
	
	user_message "detected $model_string ($model) with ecid $ecid"
	
	persistent_path="${boot_base}_$ecid"
}

# MARK: get and extract ipsws
# iphone 7/7p use 8/8p files respectively, both need a couple from ipad 7

function get_and_extract_ipsws
{
	user_message 'fetching and extracting ipsws'
	
	if [[ $size == 7 ]]
	then
		if [[ ! -e "$deps_path/iPhone_4.7_P3_15.8.8_19H422_Restore.ipsw" ]]
		then
			curl -Lf 'https://updates.cdn-apple.com/2025FallFCS/fullrestores/122-77496/774C7319-F63C-4C05-9C6C-49F5F0966540/iPhone_4.7_P3_15.8.8_19H422_Restore.ipsw' -o "$deps_path/iPhone_4.7_P3_15.8.8_19H422_Restore.ipsw"
		fi
		if [[ ! -e "$deps_path/iPhone_4.7_P3_16.6.1_20G81_Restore.ipsw" ]]
		then
			curl -Lf 'https://updates.cdn-apple.com/2023SummerFCS/fullrestores/042-43931/986016B7-AA6B-4745-8758-A53D80C16E0D/iPhone_4.7_P3_16.6.1_20G81_Restore.ipsw' -o "$deps_path/iPhone_4.7_P3_16.6.1_20G81_Restore.ipsw"
		fi
		
		unzip -q "$deps_path/iPhone_4.7_P3_15.8.8_19H422_Restore.ipsw" -d 15_iphone_7
		img4 -i 15_iphone_7/Firmware/all_flash/LLB.d10.RELEASE.im4p -o llb.bin -k 3a8d41070ef7f96788d1d3efa1057ff359bb663cc265853ea5c72dac0f06dc6686640ae93db6d3fc8c48edd42a606ad2
		img4 -i 15_iphone_7/Firmware/all_flash/DeviceTree.$model.im4p -o dt.bin
		
		unzip -q "$deps_path/iPhone_4.7_P3_16.6.1_20G81_Restore.ipsw" -d 16_iphone_8
		asr --source 16_iphone_8/096-57051-083.dmg --target root.dmg --embed --erase
		cp 16_iphone_8/096-56798-083.dmg os.dmg
		cp 16_iphone_8/Firmware/096-56798-083.dmg.trustcache os.dmg.trustcache
		cp 16_iphone_8/Firmware/096-56798-083.dmg.root_hash os.dmg.root_hash
		cp 16_iphone_8/096-57613-084.dmg app.dmg
		cp 16_iphone_8/Firmware/096-57613-084.dmg.trustcache app.dmg.trustcache
		cp 16_iphone_8/Firmware/096-57613-084.dmg.root_hash app.dmg.root_hash
	fi
	
	if [[ $size == 7p ]]
	then
		if [[ ! -e "$deps_path/iPhone_5.5_P3_15.8.8_19H422_Restore.ipsw" ]]
		then
			curl -Lf 'https://updates.cdn-apple.com/2025FallFCS/fullrestores/122-77525/29E86E57-1478-4ABD-BF2F-3CA41EF1CB7E/iPhone_5.5_P3_15.8.8_19H422_Restore.ipsw' -o "$deps_path/iPhone_5.5_P3_15.8.8_19H422_Restore.ipsw"
		fi
		if [[ ! -e "$deps_path/iPhone_5.5_P3_16.6.1_20G81_Restore.ipsw" ]]
		then
			curl -Lf 'https://updates.cdn-apple.com/2023SummerFCS/fullrestores/042-44608/A7EDB45C-7089-455F-94F4-B34285DCB33F/iPhone_5.5_P3_16.6.1_20G81_Restore.ipsw' -o "$deps_path/iPhone_5.5_P3_16.6.1_20G81_Restore.ipsw"
		fi
		
		unzip -q "$deps_path/iPhone_5.5_P3_15.8.8_19H422_Restore.ipsw" -d 15_iphone_7p
		img4 -i 15_iphone_7p/Firmware/all_flash/LLB.d11.RELEASE.im4p -o llb.bin -k 184847ebde1fe89dc475c4db2e519e929e2e6101a21f275956881df6d056b6b761670b9afb0e4d9c84bf6bcba14d832e
		img4 -i 15_iphone_7p/Firmware/all_flash/DeviceTree.$model.im4p -o dt.bin
		
		unzip -q "$deps_path/iPhone_5.5_P3_16.6.1_20G81_Restore.ipsw" -d 16_iphone_8p
		asr --source 16_iphone_8p/096-57032-083.dmg --target root.dmg --embed --erase
		cp 16_iphone_8p/096-56666-083.dmg os.dmg
		cp 16_iphone_8p/Firmware/096-56666-083.dmg.trustcache os.dmg.trustcache
		cp 16_iphone_8p/Firmware/096-56666-083.dmg.root_hash os.dmg.root_hash
		cp 16_iphone_8p/096-57613-084.dmg app.dmg
		cp 16_iphone_8p/Firmware/096-57613-084.dmg.trustcache app.dmg.trustcache
		cp 16_iphone_8p/Firmware/096-57613-084.dmg.root_hash app.dmg.root_hash
	fi
	
	unzip -q "$deps_path/iPad_10.2_16.6.1_20G81_Restore.ipsw" -d 16_ipad_7
}

# MARK: build rootfs

function build_rootfs
{
	user_message 'mounting disk images'
	
	if [[ $size == 7 ]]
	then
		mkdir mount_15_iphone_7 mount_16_iphone_8
		hdiutil attach -noverify 15_iphone_7/098-68844-067.dmg -mountpoint mount_15_iphone_7
		hdiutil attach -noverify 16_iphone_8/096-57051-083.dmg -mountpoint mount_16_iphone_8
	fi
	
	if [[ $size == 7p ]]
	then
		mkdir mount_15_iphone_7p mount_16_iphone_8p
		hdiutil attach -noverify 15_iphone_7p/098-68728-067.dmg -mountpoint mount_15_iphone_7p
		hdiutil attach -noverify 16_iphone_8p/096-57032-083.dmg -mountpoint mount_16_iphone_8p
	fi
	
	mkdir mount_16_ipad_7
	hdiutil attach -noverify 16_ipad_7/096-57220-083.dmg -mountpoint mount_16_ipad_7
	
	mkdir mount_root
	hdiutil attach root.dmg -mountpoint mount_root
	
	# files from Nicole's dsc extractor
	# AGXMetalA10, dispatchThreads:threadsPerThreadgroup: shim -- metal, pride wallpaper
	# H9ISP.mediacapture, H9ISPServices -- camera (blank without)
	# HDR.videoprocessor -- camera (crashes repeatedly without)
	
	user_message 'copying dsc extracted files'
	
	cp -R mount_16_ipad_7/System/Library/Extensions/AGXMetalA10.bundle mount_root/System/Library/Extensions
	cp "$artifacts_path/dyld cache/AGXMetalA10" mount_root/System/Library/Extensions/AGXMetalA10.bundle
	cp "$artifacts_path/dyld cache/metal_shim.dylib" mount_root/System/Library
	cp "$artifacts_path/dyld cache/H9ISP.mediacapture" mount_root/System/Library/MediaCapture
	cp -R mount_15_iphone_7*/System/Library/PrivateFrameworks/H9ISPServices.framework mount_root/System/Library/PrivateFrameworks
	cp "$artifacts_path/dyld cache/H9ISPServices" mount_root/System/Library/PrivateFrameworks/H9ISPServices.framework
	cp "$artifacts_path/dyld cache/HDR.videoprocessor" mount_root/System/Library/VideoProcessors
	
	user_message 'copying multitouch firmware'
	
	cp -R mount_15_iphone_7*/usr/share/firmware/multitouch mount_root/usr/share/firmware
	
	# additionally requires boot-arg to skip signature check
	
	user_message 'copying wifi firmware'
	
	cp -R mount_15_iphone_7*/usr/share/firmware/wifi/C-4355__s-C0 mount_root/System/Library/DriverExtensions/com.apple.DriverKit-AppleBCMWLAN.dext/Firmware
	
	user_message 'fixing camera plist'
	
	if [[ $size == 7 ]]
	then
		# new keys by comparing iphone 8 ios 15/16 (freezes without)
		
		cp mount_15_iphone_7/System/Library/PrivateFrameworks/CMCapture.framework/D101/AVCaptureSession.plist .
		PlistBuddy AVCaptureSession.plist -c 'add AVCaptureDevices:0:stillImageNoiseReductionAndFusionScheme integer 2'
		PlistBuddy AVCaptureSession.plist -c 'add AVCaptureDevices:1:stillImageNoiseReductionAndFusionScheme integer 2'
		cp AVCaptureSession.plist mount_root/System/Library/PrivateFrameworks/CMCapture.framework/D201
		cp AVCaptureSession.plist mount_root/System/Library/PrivateFrameworks/CMCapture.framework/D20
	fi

	if [[ $size == 7p ]]
	then
		# new keys by comparing iphone 8p ios 15/16 (freezes without)
		# skip missing StereoFusion.videoprocessor (never saves back camera photos without)
		
		cp mount_15_iphone_7p/System/Library/PrivateFrameworks/CMCapture.framework/D111/AVCaptureSession.plist .
		PlistBuddy AVCaptureSession.plist -c 'add AVCaptureDevices:0:stillImageNoiseReductionAndFusionScheme integer 2'
		PlistBuddy AVCaptureSession.plist -c 'add AVCaptureDevices:2:PortraitEffectsMatteMainImageDownscalingFactor integer 2'
		PlistBuddy AVCaptureSession.plist -c 'delete AVCaptureDevices:2:MultiStream:AVCaptureDeviceFormats:12MP:StereoFusionSupported'
		PlistBuddy AVCaptureSession.plist -c 'add AVCaptureDevices:3:stillImageNoiseReductionAndFusionScheme integer 2'
		cp AVCaptureSession.plist mount_root/System/Library/PrivateFrameworks/CMCapture.framework/D211
		cp AVCaptureSession.plist mount_root/System/Library/PrivateFrameworks/CMCapture.framework/D21
	fi
	
	# downgrade to ios 15 because ios 16 lacks 7p routing info (weirdly, has regular 7)
	# Nicole's featureflags to load the ios 15 speaker protection model
	# and per-model tunings files (symlinks due to DT spoof)
	
	user_message 'fixing virtual audio'
	
	rm -rf mount_root/Library/Audio/Plug-Ins/HAL/VirtualAudio.plugin
	cp -R mount_15_iphone_7*/Library/Audio/Plug-Ins/HAL/VirtualAudio.plugin mount_root/Library/Audio/Plug-Ins/HAL

	cp mount_root/System/Library/FeatureFlags/Domain/VirtualAudio.plist .
	PlistBuddy VirtualAudio.plist -c 'delete siri_ducking_for_speaker'
	PlistBuddy VirtualAudio.plist -c 'delete siri_recording_flexibility'
	cp VirtualAudio.plist mount_root/System/Library/FeatureFlags/Domain
	
	user_message 'copying audio tunings'
	
	if [[ $size == 7 ]]
	then
		rm -rf mount_root/Library/Audio/Tunings/D201 mount_root/Library/Audio/Tunings/D20
		cp -R mount_15_iphone_7/Library/Audio/Tunings/D101 mount_15_iphone_7/Library/Audio/Tunings/D10 mount_root/Library/Audio/Tunings
		ln -s D101 mount_root/Library/Audio/Tunings/D201
		ln -s D10 mount_root/Library/Audio/Tunings/D20
	fi
	
	if [[ $size == 7p ]]
	then
		rm -rf mount_root/Library/Audio/Tunings/D211 mount_root/Library/Audio/Tunings/D21
		cp -R mount_15_iphone_7p/Library/Audio/Tunings/D111 mount_15_iphone_7p/Library/Audio/Tunings/D11 mount_root/Library/Audio/Tunings
		ln -s D111 mount_root/Library/Audio/Tunings/D211
		ln -s D11 mount_root/Library/Audio/Tunings/D21
	fi
	
	# Nicole's custom plists, prevents extreme slowdowns
	# (or no slowdown but potential hardware damage, if we just delete them!)
	
	user_message 'fixing thermal monitor'
	
	cp "$artifacts_path/thermal monitor/D20AP-Info.plist" mount_root/System/Library/ThermalMonitor
	cp "$artifacts_path/thermal monitor/D20AP-Info.plist" mount_root/System/Library/ThermalMonitor/D201AP-Info.plist
	cp "$artifacts_path/thermal monitor/D21AP-Info.plist" mount_root/System/Library/ThermalMonitor
	cp "$artifacts_path/thermal monitor/D21AP-Info.plist" mount_root/System/Library/ThermalMonitor/D211AP-Info.plist
	
	# stash "staged_system_apps" somewhere it won't be mounted over by data volume
	# move back into "/var" at first boot (palera1n's jbinit runs the script)
	# setting a passcode breaks this approach -- "/var" is no longer accessible?
	
	user_message 'preparing staged system apps'
	
	mv mount_root/private/var/staged_system_apps mount_root/
	
	mkdir mount_root/private/etc/rc.d
	echo '#!/cores/binpack/bin/sh
set -e
/sbin/mount -uw /
/cores/binpack/bin/rm -rf /private/var/staged_system_apps
/cores/binpack/bin/mv /staged_system_apps /private/var
/cores/binpack/bin/rm /private/etc/rc.d/move_staged_apps.sh' > mount_root/private/etc/rc.d/move_staged_apps.sh
	chmod +x mount_root/private/etc/rc.d/move_staged_apps.sh
	
	user_message 'unmounting disk images'
	
	for mount_point in mount_*
	do
		hdiutil detach $mount_point
	done
}

# MARK: tar

function collect_restore_files
{
	# use a tar to avoid many separate ssh commands
	# ssh disconnects will cleanly retry the entire file, rather than leaving confusing state..
	
	# mnt5 -- hardware
	# mnt6 -- preboot
	# mnt8 -- added ios 16 system volume
	
	user_message 'collecting files into tar'
	
	mkdir -p tar_root/mnt8 tar_root/mnt6/cryptex1/current tar_root/mnt6/Cryptexes/OS tar_root/mnt6/Cryptexes/App tar_root/mnt6/$preboot_folder/usr/standalone/firmware/FUD tar_root/mnt6/$preboot_folder/usr/local/standalone/firmware/Baseband tar_root/mnt6/$preboot_folder/System/Library/Caches/com.apple.kernelcaches tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata
	
	# root volume, to be inverted
	
	cp root.dmg tar_root/mnt8
	
	# cryptex
	
	cp os.dmg tar_root/mnt6/cryptex1/current
	cp os.dmg.trustcache tar_root/mnt6/cryptex1/current
	cp os.dmg.root_hash tar_root/mnt6/cryptex1/current
	cp app.dmg tar_root/mnt6/cryptex1/current
	cp app.dmg.trustcache tar_root/mnt6/cryptex1/current
	cp app.dmg.root_hash tar_root/mnt6/cryptex1/current
	
	cp im4m tar_root/mnt6/cryptex1/current/apticket.d201ap.$ecid.im4m
	cp im4m tar_root/mnt6/cryptex1/current/apticket.d20ap.$ecid.im4m
	cp im4m tar_root/mnt6/cryptex1/current/apticket.d211ap.$ecid.im4m
	cp im4m tar_root/mnt6/cryptex1/current/apticket.d21ap.$ecid.im4m
	
	# AVE
	
	img4 -i 16_ipad_7/Firmware/ave/AppleAVE2FW_H9.im4p -M im4m -o tar_root/mnt6/$preboot_folder/usr/standalone/firmware/FUD/EVA.img4
	
	# device tree, with iphone 8/8p spoof (camera, location..)
	
	devicetree-parse dt.bin | sed 's/D101AP/D201AP/g;s/D10AP/D20AP/g;s/D111AP/D211AP/g;s/D11AP/D21AP/g' > dt.json
	devicetree-repack dt.json dt2.bin
	img4 -i dt2.bin -A -T dtre -M im4m -o tar_root/mnt6/$preboot_folder/usr/standalone/firmware/devicetred.img4
	
	# Nicole's custom kc (pmu, charger, mca, maggie, uart hid, codec, mav baseband, display pmu, lcd, speaker amp, convoy, prox...)
	
	img4 -i "$artifacts_path/custom_kc.im4p" -M im4m -o tar_root/mnt6/$preboot_folder/System/Library/Caches/com.apple.kernelcaches/kernelcachd
	
	# link new locations for modem firmware and FDR files
	
	if [[ $modem == ice ]]
	then
		ln -s ICE16 tar_root/mnt6/$preboot_folder/usr/local/standalone/firmware/Baseband/ICE17
		
		ln -s bbcl-00000060-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbcl-00000065-$baseband_file_suffix
		ln -s bbpc-00000060-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbpc-00000065-$baseband_file_suffix
		ln -s bbpv-00000060-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbpv-00000065-$baseband_file_suffix
	fi

	if [[ $modem == mav ]]
	then
		ln -s Mav16 tar_root/mnt6/$preboot_folder/usr/local/standalone/firmware/Baseband/Mav17
		
		ln -s bbcl-009540E1-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbcl-0003B0E1-$baseband_file_suffix
		ln -s bbpc-009540E1-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbpc-0003B0E1-$baseband_file_suffix
		ln -s bbpv-009540E1-$baseband_file_suffix tar_root/mnt5/FactoryData/System/Library/Caches/com.apple.factorydata/bbpv-0003B0E1-$baseband_file_suffix
	fi
	
	tar cf restore.tar -C tar_root .
	
	user_message 'building boot files'
	
	rm -rf "$persistent_path"
	mkdir "$persistent_path"
	
	iBoot64Patcher llb.bin llb2.bin
	iBootpatch2 -RF -i llb2.bin -o llb3.bin
	img4 -i llb3.bin -A -T ibss -M im4m -o "$persistent_path/llb.img4"
}

# MARK: actually restore

function do_restore
{
	user_message 'adding new system volume'
	
	ios_ssh /sbin/newfs_apfs -A -D -o role=r -v Xystem /dev/disk0s1
	ios_ssh /usr/sbin/nvram p1-fakefs-rootdev=disk1s8
	
	user_message 'mounting volumes'
	
	ios_ssh /sbin/mount_apfs disk0s1s5 /mnt5
	ios_ssh /sbin/mount_apfs disk0s1s6 /mnt6
	ios_ssh /sbin/mount_apfs disk0s1s8 /mnt8
	
	user_message 'sending tar (this is slow)'
	
	ios_scp_to restore.tar /mnt8
	
	# change to "/" or it extracts under "/var/root", lol
	# don't update modification times, because it fails on the "mntN" folders
	# don't update folder permissions for the same reason
	
	user_message 'extracting tar (this is also slow)'
	
	ios_ssh /usr/bin/tar xf /mnt8/restore.tar -C / -m --no-overwrite-dir
	
	user_message 'disabling iOS 15'
	
	ios_ssh mv /mnt6/$preboot_folder/System/Library/Caches/com.apple.kernelcaches/kernelcache /mnt6/$preboot_folder/System/Library/Caches/com.apple.kernelcaches/kernelcache.old
	
	if user_prompt_yes_no 'remove iOS 15 completely? this reclaims about 7 GB, but any issue with iOS 16 will require a full restore.'
	then
		user_message 'wiping original root volume'
		ios_ssh /sbin/newfs_apfs disk0s1s1
	else
		user_message "iOS 15 is left intact; you may remove it later using the following command (in iOS 16, e.g. over palera1n's SSH server or a Terminal tweak)"
		user_message '• newfs_apfs disk1s1'
	fi
	
	user_message 'unmounting volumes'
	
	ios_ssh /sbin/umount /mnt5
	ios_ssh /sbin/umount /mnt6
	ios_ssh /sbin/umount /mnt8
	
	user_message 'inverting system volume'
	
	ios_ssh /System/Library/Filesystems/apfs.fs/apfs_invert -d /dev/disk0s1 -s 8 -n root.dmg
	
	ios_ssh /sbin/reboot
}

check_and_get_deps

if [[ -n "$(ls -d "$boot_base"* 2> /dev/null)" ]] && user_prompt_yes_no 'boot an already restored iphone?'
then
	user_dfu_helper
	dfu_ecid="$(get_dfu_ecid)"
	persistent_path="${boot_base}_$dfu_ecid"
	
	if [[ ! -e "$persistent_path/llb.img4" ]]
	then
		user_message "no boot files found for this iphone ($dfu_ecid)"
		exit 1
	fi
	
	boot_device
	
	user_message 'all done!'
	
	exit 0
fi

user_message 'before proceeding, please do the following'
user_message '• backup any important data'
user_message '• restore ios 15.8.8'
user_message '• setup and activate; \e[4mdo not set a passcode\e[24m or touch id'
user_message '• you may set a passcode and touch id in ios 16'

boot_ssh_ramdisk
get_boot_info

get_and_extract_ipsws
build_rootfs
collect_restore_files

if ! user_prompt_yes_no 'ready to restore. really do it?'
then
	user_message 'the iphone has not been modified'
	
	ios_ssh /sbin/reboot
	
	exit 0
fi

do_restore

user_message 'all done! you may (hopefully) run the script again to boot ios 16'
