# SPDX-License-Identifier: Apache-2.0
# Hazards around the multiplier and the iterative divider (T6): dependent chains without
# gaps, write-after-write between units of different latency, results used by loads, stores
# and branches, independent instructions while the divider is busy, rd = x0, and wrong-path
# multiplies and divides behind a taken branch or jump that must leave no trace.

#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV64U
RVTEST_CODE_BEGIN

  #-------------------------------------------------------------
  # Dependent chains
  #-------------------------------------------------------------

  # mul -> mul -> mul (3^5 = 243)
  TEST_CASE( 2, a0, 243, \
    li a1, 3; \
    mul a0, a1, a1; \
    mul a0, a0, a1; \
    mul a0, a0, a1; \
    mul a0, a0, a1; \
  )

  # div -> div -> div (1000 / 2 / 5 / 10 = 10)
  TEST_CASE( 3, a0, 10, \
    li a0, 1000; li a1, 2; li a2, 5; li a3, 10; \
    div a0, a0, a1; \
    div a0, a0, a2; \
    div a0, a0, a3; \
  )

  # mul -> div -> mul -> rem ((7 * 6) / 4 * 9 rem 5 = 90 rem 5 = 0, then + 3)
  TEST_CASE( 4, a0, 3, \
    li a1, 7; li a2, 6; li a3, 4; li a4, 9; li a5, 5; \
    mul a0, a1, a2; \
    div a0, a0, a3; \
    mul a0, a0, a4; \
    rem a0, a0, a5; \
    addi a0, a0, 3; \
  )

  # Both sources from the divider and the multiplier in flight at once
  TEST_CASE( 5, a0, 31, \
    li a1, 100; li a2, 7; li a3, 3; \
    div a4, a1, a2; \
    mul a5, a2, a3; \
    add a0, a4, a5; \
    addi a0, a0, -4; \
  )

  #-------------------------------------------------------------
  # Write after write: the later write must win
  #-------------------------------------------------------------

  # div then mul to the same rd
  TEST_CASE( 6, a0, 12, \
    li a1, 1000; li a2, 3; li a3, 4; \
    div a0, a1, a2; \
    mul a0, a2, a3; \
  )

  # mul then ALU to the same rd
  TEST_CASE( 7, a0, 5, \
    li a1, 1000; li a2, 3; \
    mul a0, a1, a2; \
    li a0, 5; \
  )

  # div then ALU to the same rd, read right after
  TEST_CASE( 8, a0, 8, \
    li a1, 1000; li a2, 3; \
    div a0, a1, a2; \
    li a0, 7; \
    addi a0, a0, 1; \
  )

  # div then load to the same rd
  TEST_CASE( 9, a0, 0x1122334455667788, \
    la a3, tdat; \
    li a1, 1000; li a2, 3; \
    div a0, a1, a2; \
    ld a0, 0(a3); \
  )

  #-------------------------------------------------------------
  # Results consumed by memory and control instructions
  #-------------------------------------------------------------

  # div result as a load address offset
  TEST_CASE( 10, a0, 0x1122334455667788, \
    la a3, tdat; \
    li a1, 64; li a2, 8; \
    div a4, a1, a2; \
    addi a4, a4, -8; \
    add a4, a4, a3; \
    ld a0, 0(a4); \
  )

  # mul result as store data, read back
  TEST_CASE( 11, a0, 391, \
    la a3, tdat2; \
    li a1, 17; li a2, 23; \
    mul a4, a1, a2; \
    sd a4, 0(a3); \
    ld a0, 0(a3); \
  )

  # load result as a divisor
  TEST_CASE( 12, a0, 2, \
    la a3, tdat3; \
    ld a2, 0(a3); \
    li a1, 14; \
    div a0, a1, a2; \
  )

  # div result decides a branch
  TEST_CASE( 13, a0, 1, \
    li a0, 0; li a1, 21; li a2, 7; li a3, 3; \
    div a4, a1, a2; \
    bne a4, a3, 1f; \
    li a0, 1; \
  1: \
  )

  # mul result as a jump target (index into a table of offsets)
  TEST_CASE( 14, a0, 2, \
    li a1, 2; li a2, 4; \
    la a3, 1f; \
    mul a4, a1, a2; \
    add a3, a3, a4; \
    li a0, 0; \
    jr a3; \
  1: li a0, 1; \
    j 2f; \
    li a0, 2; \
  2: \
  )

  #-------------------------------------------------------------
  # Independent work while the divider is busy
  #-------------------------------------------------------------

  TEST_CASE( 15, a0, 0x2a2a, \
    li a1, 0x7fffffffffff; li a2, 3; \
    divu a5, a1, a2; \
    li a0, 0x2a; \
    slli a0, a0, 8; \
    ori a0, a0, 0x2a; \
    addi a6, a0, 1; \
    xor a6, a6, a0; \
  )
  # ... and its result is still correct afterwards
  TEST_CASE( 16, a5, 0x2aaaaaaaaaaa, \
    li a1, 0x7fffffffffff; li a2, 3; \
    divu a5, a1, a2; \
    li a0, 1; li a6, 2; li a7, 3; \
  )

  #-------------------------------------------------------------
  # rd = x0
  #-------------------------------------------------------------

  TEST_CASE( 17, a0, 0, \
    li a1, 1000; li a2, 3; \
    div x0, a1, a2; \
    mul x0, a1, a2; \
    add a0, x0, x0; \
  )

  #-------------------------------------------------------------
  # Wrong-path multiplies and divides must leave no trace
  #-------------------------------------------------------------

  # behind a taken branch
  TEST_CASE( 18, a0, 5, \
    li a0, 5; li a1, 1000; li a2, 3; \
    beq x0, x0, 1f; \
    div a0, a1, a2; \
    mul a0, a1, a2; \
    rem a0, a1, a2; \
  1: \
  )

  # behind a jump, followed by a use of the same register
  TEST_CASE( 19, a0, 6, \
    li a0, 5; li a1, 1000; li a2, 3; \
    j 1f; \
    divu a0, a1, a2; \
    mulhu a0, a1, a2; \
  1: addi a0, a0, 1; \
  )

  # a divide in the shadow of a taken branch right after another divide
  TEST_CASE( 20, a0, 333, \
    li a1, 1000; li a2, 3; \
    div a0, a1, a2; \
    beq x0, x0, 1f; \
    div a0, a2, a2; \
  1: \
  )

  # a taken branch that depends on a divide, with a divide on the wrong path
  TEST_CASE( 21, a0, 9, \
    li a0, 9; li a1, 1000; li a2, 1000; \
    divu a3, a1, a2; \
    bnez a3, 1f; \
    divu a0, a1, a3; \
  1: \
  )

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

  .align 3
tdat:  .dword 0x1122334455667788
tdat2: .dword 0
tdat3: .dword 7

RVTEST_DATA_END
