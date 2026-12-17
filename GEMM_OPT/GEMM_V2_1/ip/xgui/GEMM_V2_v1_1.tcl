# Definitional proc to organize widgets for parameters.
proc init_gui { IPINST } {
  ipgui::add_param $IPINST -name "Component_Name"
  #Adding Page
  set Page_0 [ipgui::add_page $IPINST -name "Page 0"]
  ipgui::add_param $IPINST -name "P_ARRAY_SIZE" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_AXI_LITE_ADDR_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_AXI_LITE_DATA_WIDTH" -parent ${Page_0}
  ipgui::add_param $IPINST -name "P_DATA_WIDTH" -parent ${Page_0}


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

