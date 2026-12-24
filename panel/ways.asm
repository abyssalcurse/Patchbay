; The way past each function that is listened to. Notes what it was called with and goes on into it, with everything as it was: the function itself
; cannot tell, whatever it takes. If patchbay_note says so (not 0), the function is not run at all, and its caller gets 0. Original code.
EXTERN patchbay_note:PROC
EXTERN g_way:QWORD

.code

WAY MACRO n
patchbay_way&n PROC FRAME
    sub rsp, 0C8h
    .allocstack 0C8h
    .endprolog
    movups [rsp+20h], xmm0
    movups [rsp+30h], xmm1
    movups [rsp+40h], xmm2
    movups [rsp+50h], xmm3
    movups [rsp+0A0h], xmm4
    movups [rsp+0B0h], xmm5
    mov [rsp+60h], rcx
    mov [rsp+68h], rdx
    mov [rsp+70h], r8
    mov [rsp+78h], r9
    mov [rsp+80h], rax
    mov [rsp+88h], r10
    mov [rsp+90h], r11
    mov ecx, n
    lea rdx, [rsp+60h]
    lea r8, [rsp+0F0h]
    call patchbay_note
    test eax, eax
    jnz leave&n
    movups xmm0, [rsp+20h]
    movups xmm1, [rsp+30h]
    movups xmm2, [rsp+40h]
    movups xmm3, [rsp+50h]
    movups xmm4, [rsp+0A0h]
    movups xmm5, [rsp+0B0h]
    mov rcx, [rsp+60h]
    mov rdx, [rsp+68h]
    mov r8, [rsp+70h]
    mov r9, [rsp+78h]
    mov rax, [rsp+80h]
    mov r10, [rsp+88h]
    mov r11, [rsp+90h]
    add rsp, 0C8h
    jmp QWORD PTR [g_way + n*8]
leave&n:
    xor eax, eax
    add rsp, 0C8h
    ret
patchbay_way&n ENDP
ENDM

WAY 0
WAY 1
WAY 2
WAY 3
WAY 4
WAY 5
WAY 6
WAY 7
WAY 8
WAY 9
WAY 10
WAY 11
WAY 12
WAY 13
WAY 14
WAY 15
WAY 16
WAY 17
WAY 18
WAY 19
WAY 20
WAY 21
WAY 22
WAY 23
WAY 24
WAY 25
WAY 26
WAY 27
WAY 28
WAY 29
WAY 30
WAY 31
WAY 32

; Where they are, for the plugin.
.data
PUBLIC g_ways
g_ways QWORD patchbay_way0, patchbay_way1, patchbay_way2, patchbay_way3, patchbay_way4, patchbay_way5, patchbay_way6
       QWORD patchbay_way7, patchbay_way8, patchbay_way9, patchbay_way10, patchbay_way11, patchbay_way12, patchbay_way13
       QWORD patchbay_way14, patchbay_way15, patchbay_way16, patchbay_way17, patchbay_way18, patchbay_way19, patchbay_way20
       QWORD patchbay_way21, patchbay_way22, patchbay_way23, patchbay_way24, patchbay_way25, patchbay_way26, patchbay_way27
       QWORD patchbay_way28, patchbay_way29, patchbay_way30, patchbay_way31, patchbay_way32

END
