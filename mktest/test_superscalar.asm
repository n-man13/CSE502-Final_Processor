	.text
	.globl main
main:
	addi t0, zero, 1
	addi t1, zero, 2
	add t2, t0, t1
	addi t3, zero, 3
	add t4, t2, t3
	addi t5, zero, 4
	add a0, t4, t5
	addi t6, zero, 5
	addi t6, zero, 6
	add a0, a0, t6
	addi t0, zero, 16
	bne a0, t0, fail
	addi t0, zero, 7
	sd t0, 0(sp)
	ld t1, 0(sp)
	sd t1, 8(sp)
	ld t2, 8(sp)
	bne t2, t1, fail
	addi t0, zero, 1
	addi t3, sp, 16
	sd t0, 0(t3)
	lr.d t1, (t3)
	addi t2, t1, 4
	sc.d t4, t2, (t3)
	bne t4, zero, fail
	amoadd.d t4, t0, (t3)
	ld t5, 0(t3)
	addi t6, zero, 6
	bne t5, t6, fail
	addi t1, zero, 5
	beq t2, t1, pass
	addi t4, zero, 99
	j fail
pass:
	addi t5, zero, 5
	bne t4, t5, fail
	addi a0, zero, 0
	ret
fail:
	addi a0, zero, 1
	ret
