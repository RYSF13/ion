#!/bin/sh
nasm ion.asm -f bin -o ion.bin
dd if=/dev/zero of=oszero count=2879 bs=512
cat ion.bin oszero > ion.img
rm oszero
