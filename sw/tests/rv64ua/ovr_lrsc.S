# SPDX-License-Identifier: Apache-2.0
# LR/SC (T7): success and failure, what keeps the reservation, the result and memory after each, a different address,
# a newer LR replacing the reservation, LR.W sign extension and SC.W width, dependent use of
# the results (a compare-and-swap loop), misaligned addresses, and LR/SC on a wrong path
# behind a taken branch.
#
# Every test first clears the reservation with an SC to `scratch`. Only an SC drops the
# reservation; plain stores, AMOs, traps and MRET keep it (D-47, as Spike does).

#include "riscv_test.h"
#include "test_macros.h"

#define CLEAR_RESERVATION la t3, scratch; sc.d t4, zero, (t3)

RVTEST_RV64U
RVTEST_CODE_BEGIN

  la s1, word0
  la s2, word1

  #-------------------------------------------------------------
  # Success and failure
  #-------------------------------------------------------------

  # LR then SC to the same address: rd = 0, memory updated
  TEST_CASE( 2, a0, 0, \
    CLEAR_RESERVATION; \
    li a1, 0x1111; sd a1, 0(s1); \
    li a2, 0x2222; \
    lr.d a3, (s1); \
    sc.d a0, a2, (s1); \
  )
  TEST_CASE( 3, a0, 0x2222, ld a0, 0(s1) )
  # LR returned the old value
  TEST_CASE( 4, a3, 0x1111, nop )

  # SC without a reservation: rd != 0, memory unchanged
  TEST_CASE( 5, a0, 0x2222, \
    CLEAR_RESERVATION; \
    li a2, 0x3333; \
    sc.d a4, a2, (s1); \
    ld a0, 0(s1); \
  )
  TEST_CASE( 6, a0, 1, snez a0, a4 )

  # A second SC after a successful one fails
  TEST_CASE( 7, a0, 1, \
    CLEAR_RESERVATION; \
    li a2, 0x4444; li a5, 0x5555; \
    lr.d a3, (s1); \
    sc.d a4, a2, (s1); \
    sc.d a0, a5, (s1); \
    snez a0, a0; \
  )
  TEST_CASE( 8, a0, 0x4444, ld a0, 0(s1) )

  #-------------------------------------------------------------
  # Addresses
  #-------------------------------------------------------------

  # SC to another address fails and leaves both words unchanged ...
  TEST_CASE( 9, a0, 1, \
    CLEAR_RESERVATION; \
    li a1, 0x6666; sd a1, 0(s2); \
    li a2, 0x7777; \
    lr.d a3, (s1); \
    sc.d a0, a2, (s2); \
    snez a0, a0; \
  )
  TEST_CASE( 10, a0, 0x6666, ld a0, 0(s2) )
  # ... and the failed SC also drops the reservation of the LR
  TEST_CASE( 11, a0, 1, \
    li a2, 0x8888; \
    sc.d a0, a2, (s1); \
    snez a0, a0; \
  )
  TEST_CASE( 12, a0, 0x4444, ld a0, 0(s1) )

  # A newer LR replaces the reservation: SC to the first address fails, to the second succeeds
  TEST_CASE( 13, a0, 1, \
    CLEAR_RESERVATION; \
    li a2, 0x9999; \
    lr.d a3, (s1); \
    lr.d a4, (s2); \
    sc.d a0, a2, (s1); \
    snez a0, a0; \
  )
  TEST_CASE( 14, a0, 0, \
    li a2, 0xaaaa; \
    lr.d a3, (s1); \
    lr.d a4, (s2); \
    sc.d a0, a2, (s2); \
  )
  TEST_CASE( 15, a0, 0xaaaa, ld a0, 0(s2) )

  #-------------------------------------------------------------
  # Word forms
  #-------------------------------------------------------------

  # LR.W sign-extends; SC.W writes only its word
  TEST_CASE( 16, a3, 0xffffffff80000000, \
    CLEAR_RESERVATION; \
    li a1, 0x0123456780000000; sd a1, 0(s1); \
    lr.w a3, (s1); \
  )
  TEST_CASE( 17, a0, 0x0123456700000005, \
    li a2, 0xfedcba9800000005; \
    sc.w a4, a2, (s1); \
    ld a0, 0(s1); \
  )
  TEST_CASE( 18, a4, 0, nop )
  # the upper word on its own
  TEST_CASE( 19, a0, 0x89abcdef00000005, \
    CLEAR_RESERVATION; \
    li a2, 0x89abcdef; \
    addi a5, s1, 4; \
    lr.w a3, (a5); \
    sc.w a4, a2, (a5); \
    ld a0, 0(s1); \
  )

  #-------------------------------------------------------------
  # Dependent use: compare-and-swap loop
  #-------------------------------------------------------------

  # increment word1 by 1 three times with LR/SC retry loops
  TEST_CASE( 20, a0, 0xaaad, \
    CLEAR_RESERVATION; \
    li a6, 3; \
  1: lr.d a3, (s2); \
    addi a3, a3, 1; \
    sc.d a4, a3, (s2); \
    bnez a4, 1b; \
    addi a6, a6, -1; \
    bnez a6, 1b; \
    ld a0, 0(s2); \
  )

  # CAS that fails on the compare (no SC executed) and leaves memory unchanged
  TEST_CASE( 21, a0, 0xaaad, \
    CLEAR_RESERVATION; \
    li a1, 0x1234; li a2, 0x5678; \
    lr.d a3, (s2); \
    bne a3, a1, 1f; \
    sc.d a4, a2, (s2); \
  1: ld a0, 0(s2); \
  )

  #-------------------------------------------------------------
  # Wrong path: LR/SC behind a taken branch must leave no trace
  #-------------------------------------------------------------

  # an LR on the wrong path sets no reservation
  TEST_CASE( 22, a0, 1, \
    CLEAR_RESERVATION; \
    li a2, 0xbbbb; \
    beq x0, x0, 1f; \
    lr.d a3, (s1); \
  1: sc.d a0, a2, (s1); \
    snez a0, a0; \
  )
  # an SC on the wrong path neither writes nor drops the reservation
  TEST_CASE( 23, a0, 0, \
    CLEAR_RESERVATION; \
    li a2, 0xcccc; li a5, 0xdddd; \
    lr.d a3, (s1); \
    beq x0, x0, 1f; \
    sc.d a4, a5, (s1); \
  1: sc.d a0, a2, (s1); \
  )
  TEST_CASE( 24, a0, 0xcccc, ld a0, 0(s1) )

  #-------------------------------------------------------------
  # Misaligned addresses raise an exception (the handler counts them in s3 and skips)
  #-------------------------------------------------------------

  TEST_CASE( 25, s3, 4, \
    CLEAR_RESERVATION; \
    li s3, 0; \
    addi a5, s1, 4; \
    lr.d a3, (a5); \
    addi a5, s1, 2; \
    lr.w a3, (a5); \
    addi a5, s1, 4; \
    sc.d a4, a2, (a5); \
    addi a5, s1, 1; \
    sc.w a4, a2, (a5); \
  )
  # the misaligned SCs did not write
  TEST_CASE( 26, a0, 0xcccc, ld a0, 0(s1) )

  #-------------------------------------------------------------
  # Only an SC drops the reservation (D-47): it survives plain stores, AMOs, traps and MRET
  #-------------------------------------------------------------

  # a store to the reserved address by this hart
  TEST_CASE( 27, a0, 0, \
    CLEAR_RESERVATION; \
    li a1, 0x1010; li a2, 0x2020; \
    lr.d a3, (s1); \
    sd a1, 0(s1); \
    sc.d a0, a2, (s1); \
  )
  TEST_CASE( 28, a0, 0x2020, ld a0, 0(s1) )

  # a store to another address
  TEST_CASE( 29, a0, 0, \
    CLEAR_RESERVATION; \
    li a1, 0x3030; li a2, 0x4040; \
    lr.d a3, (s1); \
    sd a1, 0(s2); \
    sc.d a0, a2, (s1); \
  )

  # an AMO to the reserved address
  TEST_CASE( 30, a0, 0, \
    CLEAR_RESERVATION; \
    li a1, 1; li a2, 0x5050; \
    lr.d a3, (s1); \
    amoadd.d a4, a1, (s1); \
    sc.d a0, a2, (s1); \
  )
  TEST_CASE( 31, a0, 0x5050, ld a0, 0(s1) )

  # a trap and its MRET between LR and SC (a misaligned load; the handler skips it).
  # Standalone Spike fails this case: its simulation loop drops reservations when it switches
  # harts, and a trap counts as a full time slice. The co-simulation steps Spike's processor
  # directly, where only an SC drops the reservation.
  TEST_CASE( 32, a0, 0, \
    CLEAR_RESERVATION; \
    li s3, 0; li a2, 0x6060; \
    lr.d a3, (s1); \
    ld a4, 1(s1); \
    sc.d a0, a2, (s1); \
  )
  TEST_CASE( 33, s3, 1, nop )
  TEST_CASE( 34, a0, 0x6060, ld a0, 0(s1) )

  TEST_PASSFAIL

  # Exceptions from the misaligned LR/SC above: count, skip the instruction, return.
  # Anything else fails the test.
  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t5, mcause
  li t6, CAUSE_MISALIGNED_LOAD
  beq t5, t6, 1f
  li t6, CAUSE_MISALIGNED_STORE
  beq t5, t6, 1f
  j fail
1:
  addi s3, s3, 1
  csrr t5, mepc
  addi t5, t5, 4
  csrw mepc, t5
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

  .align 3
word0:   .dword 0
word1:   .dword 0
scratch: .dword 0

RVTEST_DATA_END
