# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"
  #Adding Page
  set Page_0 [ipgui::add_page $IPINST -name "Page 0"]
  ipgui::add_param $IPINST -name "P_ACCUM_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_ARRAY_SIZE" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_AXI_LITE_ADDR_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_AXI_LITE_DATA_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_DATA_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_FEATURE_BUFFER_DEPTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_K_BLOCK_COUNT_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_N_BLOCK_COUNT_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_OUTPUT_BUFFER_DEPTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_ROW_COUNT_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_SHIFT_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_WEIGHT_BUFFER_DEPTH" -parent ${Page_0}


}

proc update_PARAM_VALUE.P_ACCUM_WIDTH { PARAM_VALUE.P_ACCUM_WIDTH } {
	# Procedure called to update P_ACCUM_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_ACCUM_WIDTH { PARAM_VALUE.P_ACCUM_WIDTH } {
	# Procedure called to validate P_ACCUM_WIDTH
	return true
}

proc update_PARAM_VALUE.P_ARRAY_SIZE { PARAM_VALUE.P_ARRAY_SIZE } {
	# Procedure called to update P_ARRAY_SIZE when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_ARRAY_SIZE { PARAM_VALUE.P_ARRAY_SIZE } {
	# Procedure called to validate P_ARRAY_SIZE
	return true
}

proc update_PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH { PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH } {
	# Procedure called to update P_AXI_LITE_ADDR_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH { PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH } {
	# Procedure called to validate P_AXI_LITE_ADDR_WIDTH
	return true
}

proc update_PARAM_VALUE.P_AXI_LITE_DATA_WIDTH { PARAM_VALUE.P_AXI_LITE_DATA_WIDTH } {
	# Procedure called to update P_AXI_LITE_DATA_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_AXI_LITE_DATA_WIDTH { PARAM_VALUE.P_AXI_LITE_DATA_WIDTH } {
	# Procedure called to validate P_AXI_LITE_DATA_WIDTH
	return true
}

proc update_PARAM_VALUE.P_DATA_WIDTH { PARAM_VALUE.P_DATA_WIDTH } {
	# Procedure called to update P_DATA_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_DATA_WIDTH { PARAM_VALUE.P_DATA_WIDTH } {
	# Procedure called to validate P_DATA_WIDTH
	return true
}

proc update_PARAM_VALUE.P_FEATURE_BUFFER_DEPTH { PARAM_VALUE.P_FEATURE_BUFFER_DEPTH } {
	# Procedure called to update P_FEATURE_BUFFER_DEPTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_FEATURE_BUFFER_DEPTH { PARAM_VALUE.P_FEATURE_BUFFER_DEPTH } {
	# Procedure called to validate P_FEATURE_BUFFER_DEPTH
	return true
}

proc update_PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH { PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH } {
	# Procedure called to update P_K_BLOCK_COUNT_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH { PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH } {
	# Procedure called to validate P_K_BLOCK_COUNT_WIDTH
	return true
}

proc update_PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH { PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH } {
	# Procedure called to update P_N_BLOCK_COUNT_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH { PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH } {
	# Procedure called to validate P_N_BLOCK_COUNT_WIDTH
	return true
}

proc update_PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH { PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH } {
	# Procedure called to update P_OUTPUT_BUFFER_DEPTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH { PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH } {
	# Procedure called to validate P_OUTPUT_BUFFER_DEPTH
	return true
}

proc update_PARAM_VALUE.P_ROW_COUNT_WIDTH { PARAM_VALUE.P_ROW_COUNT_WIDTH } {
	# Procedure called to update P_ROW_COUNT_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_ROW_COUNT_WIDTH { PARAM_VALUE.P_ROW_COUNT_WIDTH } {
	# Procedure called to validate P_ROW_COUNT_WIDTH
	return true
}

proc update_PARAM_VALUE.P_SHIFT_WIDTH { PARAM_VALUE.P_SHIFT_WIDTH } {
	# Procedure called to update P_SHIFT_WIDTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_SHIFT_WIDTH { PARAM_VALUE.P_SHIFT_WIDTH } {
	# Procedure called to validate P_SHIFT_WIDTH
	return true
}

proc update_PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH { PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH } {
	# Procedure called to update P_WEIGHT_BUFFER_DEPTH when any of the dependent parameters in the arguments change
}

proc validate_PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH { PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH } {
	# Procedure called to validate P_WEIGHT_BUFFER_DEPTH
	return true
}


proc update_MODELPARAM_VALUE.P_AXI_LITE_DATA_WIDTH { MODELPARAM_VALUE.P_AXI_LITE_DATA_WIDTH PARAM_VALUE.P_AXI_LITE_DATA_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_AXI_LITE_DATA_WIDTH}] ${MODELPARAM_VALUE.P_AXI_LITE_DATA_WIDTH}
}

proc update_MODELPARAM_VALUE.P_AXI_LITE_ADDR_WIDTH { MODELPARAM_VALUE.P_AXI_LITE_ADDR_WIDTH PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_AXI_LITE_ADDR_WIDTH}] ${MODELPARAM_VALUE.P_AXI_LITE_ADDR_WIDTH}
}

proc update_MODELPARAM_VALUE.P_ARRAY_SIZE { MODELPARAM_VALUE.P_ARRAY_SIZE PARAM_VALUE.P_ARRAY_SIZE } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_ARRAY_SIZE}] ${MODELPARAM_VALUE.P_ARRAY_SIZE}
}

proc update_MODELPARAM_VALUE.P_DATA_WIDTH { MODELPARAM_VALUE.P_DATA_WIDTH PARAM_VALUE.P_DATA_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_DATA_WIDTH}] ${MODELPARAM_VALUE.P_DATA_WIDTH}
}

proc update_MODELPARAM_VALUE.P_SHIFT_WIDTH { MODELPARAM_VALUE.P_SHIFT_WIDTH PARAM_VALUE.P_SHIFT_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_SHIFT_WIDTH}] ${MODELPARAM_VALUE.P_SHIFT_WIDTH}
}

proc update_MODELPARAM_VALUE.P_WEIGHT_BUFFER_DEPTH { MODELPARAM_VALUE.P_WEIGHT_BUFFER_DEPTH PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_WEIGHT_BUFFER_DEPTH}] ${MODELPARAM_VALUE.P_WEIGHT_BUFFER_DEPTH}
}

proc update_MODELPARAM_VALUE.P_FEATURE_BUFFER_DEPTH { MODELPARAM_VALUE.P_FEATURE_BUFFER_DEPTH PARAM_VALUE.P_FEATURE_BUFFER_DEPTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_FEATURE_BUFFER_DEPTH}] ${MODELPARAM_VALUE.P_FEATURE_BUFFER_DEPTH}
}

proc update_MODELPARAM_VALUE.P_OUTPUT_BUFFER_DEPTH { MODELPARAM_VALUE.P_OUTPUT_BUFFER_DEPTH PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_OUTPUT_BUFFER_DEPTH}] ${MODELPARAM_VALUE.P_OUTPUT_BUFFER_DEPTH}
}

proc update_MODELPARAM_VALUE.P_ACCUM_WIDTH { MODELPARAM_VALUE.P_ACCUM_WIDTH PARAM_VALUE.P_ACCUM_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_ACCUM_WIDTH}] ${MODELPARAM_VALUE.P_ACCUM_WIDTH}
}

proc update_MODELPARAM_VALUE.P_ROW_COUNT_WIDTH { MODELPARAM_VALUE.P_ROW_COUNT_WIDTH PARAM_VALUE.P_ROW_COUNT_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_ROW_COUNT_WIDTH}] ${MODELPARAM_VALUE.P_ROW_COUNT_WIDTH}
}

proc update_MODELPARAM_VALUE.P_K_BLOCK_COUNT_WIDTH { MODELPARAM_VALUE.P_K_BLOCK_COUNT_WIDTH PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_K_BLOCK_COUNT_WIDTH}] ${MODELPARAM_VALUE.P_K_BLOCK_COUNT_WIDTH}
}

proc update_MODELPARAM_VALUE.P_N_BLOCK_COUNT_WIDTH { MODELPARAM_VALUE.P_N_BLOCK_COUNT_WIDTH PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH } {
	# Procedure called to set VHDL generic/Verilog parameter value(s) based on TCL parameter value
	set_property value [get_property value ${PARAM_VALUE.P_N_BLOCK_COUNT_WIDTH}] ${MODELPARAM_VALUE.P_N_BLOCK_COUNT_WIDTH}
}

