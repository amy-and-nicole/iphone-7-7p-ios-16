img4 -i 16_ipad_pro_2/Firmware/all_flash/sep-firmware.j121.RELEASE.im4p -o sep_16_ipad_pro_2_decrypted.bin -k 05b50f62ad1ef840f4437ce23f2a212a8f636f9ef8d450c68fd2a6f2824b625e11efd622bb1460dfaec71b99378911c3
dd if=sep_16_ipad_pro_2_decrypted.bin bs=65536 skip=1 of=sep_16_ipad_pro_2_lzvn.bin
lzvn -d sep_16_ipad_pro_2_lzvn.bin sep_16_ipad_pro_2.bin

# patches inside compressed data

echo -n '\x10' | dd conv=notrunc bs=1 of=sep_16_ipad_pro_2.bin seek=641680
echo -n '\x00\xbf\x00\xbf' | dd conv=notrunc bs=1 of=sep_16_ipad_pro_2.bin seek=2482134

lzvn -e sep_16_ipad_pro_2.bin sep_16_ipad_pro_2_lzvn.bin
dd conv=notrunc bs=65536 seek=1 if=sep_16_ipad_pro_2_lzvn.bin of=sep_16_ipad_pro_2_decrypted.bin

# patches in small loader code outside compressed data

echo -n '\x00\xf0\x20\xe3' | dd conv=notrunc bs=1 of=sep_16_ipad_pro_2_decrypted.bin seek=5580
echo -n '\xbc\x6a\x13\x00' | dd conv=notrunc bs=1 seek=16 of=sep_16_ipad_pro_2_decrypted.bin

openssl enc -aes-256-cbc -iv eb23caee9d54c263e83bf0ec0aba2313 -K 6d4188f5158a5072cec1dba9b2c797f344351b23aa2ed23e92849a3b5d7be0fd -in sep_16_ipad_pro_2_decrypted.bin -out sep_ipadpro_with_ipad7_key.bin
img4 -i 16_ipad_7/Firmware/all_flash/sep-firmware.j172.RELEASE.im4p -R sep_ipadpro_with_ipad7_key.bin -o sep_amy.im4p
