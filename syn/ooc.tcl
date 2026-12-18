# SPDX-License-Identifier: CERN-OHL-P-2.0
# Out-of-context synthesis, place and route of the core (F2). Run through `make syn`:
#
#   vivado -mode batch -source syn/ooc.tcl -tclargs <key> <value> ...
#     flist   Verilator file list to read (rtl/core/core.f)
#     top     top module (overisc_core_top)
#     part    FPGA part (xc7a100tcsg324-1)
#     period  clock period constraint in ns (5.0)
#     out     directory for checkpoints and reports
#     result  file to write the one-line summary to (JSON)
#
# The file list is the Verilator .f (D-26): `-F <file>` nests a list relative to the including
# list, `+incdir+<dir>` and `+define+<name>[=<value>]` are honored, `//` starts a comment.
#
# Fmax is estimated as 1000 / (period - WNS) from the routed design. Inputs and outputs are not
# constrained, so it reflects the paths between registers inside the core.

proc arg {name default} {
  global argv
  set i [lsearch -exact $argv $name]
  if {$i < 0} { return $default }
  return [lindex $argv [expr {$i + 1}]]
}

# Expands a Verilator file list into source files, include directories and defines.
proc read_flist {path srcs_var incs_var defs_var} {
  upvar $srcs_var srcs $incs_var incs $defs_var defs
  set dir [file dirname [file normalize $path]]
  set fh [open $path r]
  set tokens {}
  foreach line [split [read $fh] "\n"] {
    set line [regsub {//.*$} $line ""]
    foreach t [split [string trim $line]] {
      if {$t ne ""} { lappend tokens $t }
    }
  }
  close $fh
  for {set i 0} {$i < [llength $tokens]} {incr i} {
    set t [lindex $tokens $i]
    if {$t eq "-F"} {
      incr i
      read_flist [file join $dir [lindex $tokens $i]] srcs incs defs
    } elseif {[string match "+incdir+*" $t]} {
      foreach d [lrange [split $t "+"] 2 end] {
        if {$d ne ""} { lappend incs [file normalize [file join $dir $d]] }
      }
    } elseif {[string match "+define+*" $t]} {
      foreach d [lrange [split $t "+"] 2 end] {
        if {$d ne ""} { lappend defs $d }
      }
    } elseif {[string index $t 0] eq "-"} {
      error "unsupported option in $path: $t"
    } else {
      lappend srcs [file normalize [file join $dir $t]]
    }
  }
}

set flist  [arg flist rtl/core/core.f]
set top    [arg top overisc_core_top]
set part   [arg part xc7a100tcsg324-1]
set period [arg period 5.0]
set out    [arg out build/syn]
set result [arg result $out/result.json]

file mkdir $out
set srcs {}
set incs {}
set defs {}
read_flist $flist srcs incs defs
puts "ooc: [llength $srcs] sources from $flist, top $top, part $part, period $period ns"

read_verilog -sv $srcs
# A net without a driver (e.g. a modport port declared in the wrong direction) lets Vivado tie it to
# a constant and remove everything behind it, so the numbers would describe a different design.
# Verilator does not catch all of these. Stop instead of recording such a result.
set_msg_config -id {Synth 8-3848} -new_severity ERROR
set opts [list -top $top -part $part -mode out_of_context]
if {[llength $incs]} { lappend opts -include_dirs $incs }
foreach d $defs { lappend opts -verilog_define $d }
synth_design {*}$opts

create_clock -name clk -period $period [get_ports clk]
# In out-of-context mode, tell Vivado where the clock comes from (a global buffer) so that clock
# delay and skew are estimated
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]
write_checkpoint -force $out/post_synth.dcp
report_utilization -file $out/utilization_synth.rpt

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $out/post_route.dcp

report_timing_summary -max_paths 10 -file $out/timing_summary.rpt
report_timing -max_paths 20 -nworst 1 -path_type full -file $out/critical_paths.rpt
report_utilization -file $out/utilization.rpt
report_utilization -hierarchical -file $out/utilization_hier.rpt

# ---- summary ----
set path [get_timing_paths -max_paths 1 -nworst 1 -setup]
set wns [get_property SLACK $path]
set fmax [format %.1f [expr {1000.0 / ($period - $wns)}]]
set util [report_utilization -return_string]
proc util_count {util pattern} {
  if {[regexp -line "^\\|\\s*${pattern}\\s*\\|\\s*(\[0-9.\]+)" $util -> n]} { return $n }
  return 0
}
set lut  [util_count $util {Slice LUTs\*?}]
set ff   [util_count $util {Slice Registers}]
set dsp  [util_count $util {DSPs}]
set bram [util_count $util {Block RAM Tile}]
set crit_from [get_property STARTPOINT_PIN $path]
set crit_to   [get_property ENDPOINT_PIN $path]

set fh [open $result w]
puts $fh [format {{"part": "%s", "top": "%s", "period_ns": %s, "wns_ns": %s, "fmax_mhz": %s, "lut": %s, "ff": %s, "dsp": %s, "bram": %s, "vivado": "%s", "critical_from": "%s", "critical_to": "%s"}} \
  $part $top $period $wns $fmax $lut $ff $dsp $bram [version -short] $crit_from $crit_to]
close $fh
puts "ooc: WNS $wns ns at $period ns -> Fmax $fmax MHz, LUT $lut, FF $ff, DSP $dsp, BRAM $bram"
