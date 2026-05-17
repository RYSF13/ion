; =================================================
; Ion - a monolithic, minimal OS in one boot sector
; By Robert Yates Stanford(gh@RYSF13)<rysf13@ya.ru>
; Based on bootOS by Oscar Toledo G.
; Commands (all 2-char):
;   ls          List directory (16-char aligned)
;   rm file     Delete file
;   fd          Format disk
;   ed          Hex editor to create files
;   cl          Clear screen
; Services:
;   int 0x20    Restart
;   int 0x21    Input key (out: AL)
;   int 0x22    Output char (in: AL)
;   int 0x23    Load file (DS:BX=name, ES:DI=dest)
;   int 0x24    Save file (DS:BX=name, ES:DI=src)
;   int 0x25    Delete file (DS:BX=name)
; =================================================

CPU 8086

stack:  equ 0x7700
line:   equ 0x7780
sector: equ 0x7800
osbase: equ 0x7a00
boot:   equ 0x7c00

entry_size:     equ 16
sector_size:    equ 512
spt:            equ 18

int_restart:    equ 0x20
int_input_key:  equ 0x21
int_output_char: equ 0x22
int_load_file:  equ 0x23
int_save_file:  equ 0x24
int_delete_file: equ 0x25

        org osbase

start:
        xor ax,ax
        mov ds,ax
        mov es,ax
        mov ss,ax
        mov sp,stack

        cld
        mov si,boot
        mov di,osbase
        mov cx,sector_size
        rep movsb

        mov si,int_0x20
        mov di,0x0020*4
        mov cl,6
.load_vec:
        movsw
        stosw
        loop .load_vec

        int int_restart

; Warm start - main command loop
restart:
        cld
        push cs
        push cs
        push cs
        pop ds
        pop es
        pop ss
        mov sp,stack

        mov al,'>'
        call input_line  ; SI -> line buffer

        cmp byte [si],0  ; Empty line?
        je restart

        mov di,commands
        lodsw            ; AX = first 2 chars
.cloop: scasw            ; DI += 2
        cmp ax,[di-2]
        je .found
        scasw            ; Skip handler address
        cmp word [di],0  ; End of table?
        jne .cloop
; Fallback: execute file with name = whole line
        mov bx,line
        mov di,boot
        int int_load_file
        jc os7
        jmp boot
.found: call [di]
        jmp restart

; Error handler: print '?' + CR, then restart
os7:
        mov al,'?'
        int int_output_char
        mov al,0x0d
        int int_output_char
        int int_restart

; rm command - delete file
rm_command:
.skip:  mov bx,si
        lodsb
        cmp al,' '
        je .skip
        int int_delete_file
        jc os7
        ret

; ls command - 16-char aligned listing
ls_command:
        call read_dir
        mov di,sector
.loop:
        cmp byte [di],0
        je .skip
        mov si,di
        mov cl,entry_size       ; ch=0 from read_dir
.char:  lodsb
        or al,al
        jnz .out
        mov al,' '
.out:   int int_output_char
        loop .char
.skip:  add di,entry_size
        cmp di,sector+sector_size
        jne .loop
        mov al,0x0d
        int int_output_char
        ret

; cl command - clear screen by resetting video mode
cls_command:
        mov ax,0x0003
        int 0x10
        ret

; Get filename length, setup DI to directory
filename_length:
        push si
        xor cx,cx
.loop:
        lodsb
        inc cx
        cmp al,0
        jne .loop
        pop si
        mov di,sector
        ret

; Load file service (int 0x23)
load_file:
        push di
        push es
        call find_file
        mov ah,0x02
shared_file:
        pop es
        pop bx
        jc ret_cf
        call disk
ret_cf:
        mov bp,sp
        rcl byte [bp+4],1
        iret

; Save file service (int 0x24)
save_file:
        push di
        push es
        push bx
        int int_delete_file
        pop bx
        call filename_length

.find:  es cmp byte [di],0
        je .empty
        call next_entry
        jne .find
        jmp shared_file

.empty: push di
        rep movsb
        call write_dir
        pop di
        call get_location
        mov ah,0x03
        jmp shared_file

; Delete file service (int 0x25)
delete_file:
        call find_file
        jc ret_cf
        mov cx,entry_size
        call write_zero_dir
        jmp ret_cf

; Find file in directory
find_file:
        push bx
        call read_dir
        pop si
        call filename_length
os6:
        push si
        push di
        push cx
        repe cmpsb
        pop cx
        pop di
        pop si
        je get_location
        call next_entry
        jne os6
        ret

next_entry:
        add di,byte entry_size
        cmp di,sector+sector_size
        stc
        ret

; Get file location (LBA -> CHS for 1.44M)
get_location:
        lea ax,[di-(sector-2*entry_size)]
        mov cl,4
        shr ax,cl
        xor dx,dx
        mov cl,spt
        div cx
        inc dx
        xchg ax,cx
        mov dh,cl
        and dh,1
        shr cx,1
        xchg cl,ch
        mov cl,dl
        clc
        ret

; fd command - format disk
format_command:
        mov di,sector
        mov cx,sector_size
        call write_zero_dir
        mov bx,osbase
        dec cx
        jmp short disk

read_dir:
        push cs
        pop es
        mov ah,0x02
        jmp short disk_dir

write_zero_dir:
        xor al,al
        rep stosb

write_dir:
        mov ah,0x03
disk_dir:
        mov bx,sector
        mov cx,0x0002
disk:
        push ax
        push bx
        push cx
        push es
        mov al,0x01
        mov dl,0x00
        int 0x13
        pop es
        pop cx
        pop bx
        pop ax
        jc disk
        ret

; Input line
input_line:
        int int_output_char
        mov si,line
        mov di,si
os1:    cmp al,0x08
        jne os2
        dec di
        dec di
        mov al,' '
        int int_output_char
        mov al,0x08
        int int_output_char
os2:    int int_input_key
        cmp al,0x0d
        jne os10
        xor al,al
os10:   stosb
        jne os1
        ret

input_key:
        mov ah,0x00
        int 0x16

output_char:
        cmp al,0x0d
        jne os3
        mov al,0x0a
        int int_output_char
        mov al,0x0d
os3:
        mov ah,0x0e
        mov bx,0x0007
        int 0x10
        iret

; ed command - hex entry
enter_command:
        mov di,boot
os23:   push di
        mov al,'h'
        call input_line
        pop di
        cmp byte [si],0
        je os20
os19:   call xdigit
        jnc os23
        mov cl,4
        shl al,cl
        xchg ax,cx
        call xdigit
        or al,cl
        stosb
        jmp os19
os20:
        mov al,'*'
        call input_line
        mov bx,si
        mov di,boot
        int int_save_file
        ret

xdigit:
        lodsb
        cmp al,0x00
        je os15
        sub al,0x30
        jc xdigit
        cmp al,0x0a
        jc os15
        sub al,0x07
        and al,0x0f
        stc
os15:   ret

; Command table: 2-char name + handler address
commands:
        dw "ls", ls_command
        dw "fd", format_command
        dw "ed", enter_command
        dw "rm", rm_command
        dw "cl", cls_command
        dw 0

int_0x20:
        dw restart
        dw input_key
        dw output_char
        dw load_file
        dw save_file
        dw delete_file

; Robert Yates Stanford<rysf13@ya.ru>
        db 'RYS' 
        times 510-($-$$) db 0x00
        db 0x55,0xaa