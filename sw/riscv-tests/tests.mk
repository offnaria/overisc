# SPDX-License-Identifier: Apache-2.0
# riscv-tests の isa/Makefile と一緒に読み込み、必要なテストだけをビルドする。
#   make -C <出力先> -f <riscv-tests>/isa/Makefile -f tests.mk src_dir=<riscv-tests>/isa <ターゲット>
# ターゲット:
#   m0      M0 で使う p 環境のテスト（ELF と .dump）と、実行対象の一覧 m0.list。
#           あわせて、M モードの CSR とトラップを試す rv64mi-p-*（M0 の完了条件には含めない）と
#           その一覧 mi.list

# M0 の完了条件から除くテスト（D-31）
m0_exclude := rv64ui-p-ma_data

m0_tests := $(rv64ui_p_tests) $(rv64um_p_tests) $(rv64ua_p_tests)

# 自作のテスト（sw/tests/<suite>/<name>.S → <suite>-p-<name>）。riscv-tests の p 環境とマクロで
# ビルドし、M0 の一覧に加える。own_dir は呼び出し側（トップの Makefile）が渡す
own_dir ?=
own_srcs := $(if $(own_dir),$(wildcard $(own_dir)/*/*.S))
own_name = $(notdir $(patsubst %/,%,$(dir $(1))))-p-$(basename $(notdir $(1)))
own_tests := $(foreach s,$(own_srcs),$(call own_name,$(s)))
own_march := -march=rv64ima_zicsr_zifencei -mabi=lp64

define own_template
$(call own_name,$(1)): $(1)
	$$(RISCV_GCC) $$(own_march) $$(RISCV_GCC_OPTS) -I$$(src_dir)/../env/p -I$$(src_dir)/macros/scalar -T$$(src_dir)/../env/p/link.ld $$< -o $$@
endef
$(foreach s,$(own_srcs),$(eval $(call own_template,$(s))))

m0_tests += $(own_tests)

# rv64mi のうち M0 の構成で意味を持たないもの: breakpoint はトリガー（Sdtrig）、pmpaddr は PMP を
# 使う。どちらも外している（D-45）
mi_exclude := rv64mi-p-breakpoint rv64mi-p-pmpaddr
mi_tests := $(rv64mi_p_tests)

m0: $(addsuffix .dump, $(m0_tests) $(mi_tests)) m0.list mi.list

m0.list: FORCE
	@printf '%s\n' $(filter-out $(m0_exclude), $(m0_tests)) > $@.tmp
	@cmp -s $@.tmp $@ && rm $@.tmp || mv $@.tmp $@

mi.list: FORCE
	@printf '%s\n' $(filter-out $(mi_exclude), $(mi_tests)) > $@.tmp
	@cmp -s $@.tmp $@ && rm $@.tmp || mv $@.tmp $@

.PHONY: m0 FORCE
