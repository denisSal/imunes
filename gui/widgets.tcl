#****f* editor.tcl/showCfg
# NAME
#   showCfg -- show configuration
# SYNOPSIS
#   showCfg $node_id
# FUNCTION
#   This procedure shows popup with configuration selected in
#   Show menu of the node above wich is the mouse pointer
# INPUTS
#   * node_id -- node id
#****
proc showCfg { node_id } {
	global main_canvas_elem

	upvar 0 ::showConfig showCfg
	upvar 0 ::lastObservedNode lastObservedNode

	#Show only if in exec mode
	if { ! [isRunningNode $node_id] } {
		return
	}

	#Dont draw again if cursor did not move
	if { [winfo pointerxy .] == $lastObservedNode } {
		return
	}

	set lastObservedNode [winfo pointerxy .]
	#Dont show popup window if 'None' or 'Route' is selected from
	#the 'Show' menu
	#Also, dont show popup window if there is no node
	if { $showCfg == "None" || $showCfg == "route" || $node_id == "" } {
		$main_canvas_elem delete -withtag showCfgPopup

		return
	}

	#Execute command on selected node and save the command output
	set output [execCmdNode $node_id "timeout 0.1 $showCfg"]
	set title "$node_id# $showCfg\n"
	append title $output

	#Call showCfgPopup
	showCfgPopup $node_id $title
}

#****f* editor.tcl/showCfgPopup
# NAME
#   showCfgPopup -- show configure popup
# SYNOPSIS
#   showCfgPopup $node_id $title
# FUNCTION
#   This procedure shows popup window
# INPUTS
#   * node_id -- node id
#   * title -- text that is going to be displayed
#****
proc showCfgPopup { node_id title } {
	global defaultFontSize main_canvas_elem

	set zoom [getActiveOption "zoom"]
	lassign [getNodeCoords $node_id] nodeX nodeY
	set x [expr {$nodeX * $zoom}]
	set y [expr {$nodeY * $zoom}]
	lassign [viewToCanvasCoords {0 0}] left top
	set width [winfo width $main_canvas_elem]
	set height [winfo height $main_canvas_elem]

	$main_canvas_elem delete showCfgPopup
	# Keep the node under the pointer current even when the popup covers it.
	set popup [$main_canvas_elem create text 0 0 -text $title -tags showCfgPopup \
		-width [expr {max(1, $width - 20)}] -font "Courier $defaultFontSize" -anchor nw -state disabled]
	lassign [$main_canvas_elem bbox $popup] x1 y1 x2 y2
	$main_canvas_elem create rectangle [expr {$x1 - 5}] [expr {$y1 - 5}] \
		[expr {$x2 + 5}] [expr {$y2 + 5}] -fill "#CECECE" -tags showCfgPopup -state disabled
	$main_canvas_elem raise $popup

	# Prefer the lower right, flip each axis independently, then clamp to the view.
	lassign [$main_canvas_elem bbox showCfgPopup] x1 y1 x2 y2
	set w [expr {$x2 - $x1}]
	set h [expr {$y2 - $y1}]
	set right [expr {$left + $width}]
	set bottom [expr {$top + $height}]
	set px [expr {$x + 30 + $w <= $right ? $x + 30 : $x - 30 - $w}]
	set py [expr {$y + 30 + $h <= $bottom ? $y + 30 : $y - 30 - $h}]
	$main_canvas_elem move showCfgPopup \
		[expr {max($left, min($px, $right - $w)) - $x1}] \
		[expr {max($top, min($py, $bottom - $h)) - $y1}]
}

#****f* editor.tcl/showRoute
# NAME
#   showRoute -- show route
# SYNOPSIS
#   showRoute $node2_id
# FUNCTION
#   This procedure shows/draws route between two selected nodes.
#   First node is being selected by clicking on it and second is
#   selected by cursor enter. Route is drawn in green color.
# INPUTS
#   * node2_id -- second node
#****
proc showRoute { node2_id } {
	global main_canvas_elem

	upvar 0 ::showConfig showCfg
	upvar 0 ::traceRouteTime traceRouteTime

	#Route can only be drawn in exec mode
	if { [getFromRunning "oper_mode"] != "exec" } {
		return
	}

	#Determine selected node
	set selected {}
	foreach obj [$main_canvas_elem find withtag "node && selected"] {
		lappend selected [lindex [$main_canvas_elem gettags $obj] 1]
	}

	#Draw route only if 'Route' option is selected form 'Show' menu
	if { $showCfg == "route" } {
		#Draw route only if one node is selected
		if { [llength $selected] != 1 } {
			if { [llength $selected] != 0 } {
				statusLineGUI "To show route, only one node can be selected."
			}
		} else {
			set node1_id $selected

			#Draw route only if both nodes work on network layer
			if {
				$node1_id != $node2_id &&
				[invokeNodeProc $node1_id "netlayer"] == "NETWORK" &&
				[invokeNodeProc $node2_id "netlayer"] == "NETWORK"
			} {
				#User notification
				statusLineGUI "Please wait. Route is being calculated."
				after 5 { set t 1 }
				vwait t

				#Get second nodes list of interfaces
				set ifaces [lsort -dictionary [ifcList $node2_id]]

				#Make your own traceroute
				set iface_id [lindex $ifaces 0]
				set ip [lindex [getIfcIPv4addrs $node2_id $iface_id] 0]
				set slashPlace [string first "/" $ip]
				set ipAddr [string range $ip 0 [expr $slashPlace-1]]
				set node_id "[getFromRunning "eid"].$node1_id"
				set hopIP ""
				set hop 0
				set n1 $node1_id
				set n2 $node1_id
				set timeExcedeed No
				set cntr 0
				set errDet 0
				while { $hopIP != $ipAddr } {
					incr hop
					set cmd [concat "exec jexec " $node_id ping -n -c 1 -m $hop -t 1 -o -s 56 $ipAddr]
					catch { eval $cmd } result

					set adBeg [string first "from" $result]
					incr adBeg 5
					set adEnd [string last ":" $result]
					incr adEnd -1
					set hopIP [string range $result $adBeg $adEnd]
					set n1 $n2
					set n2 [findNode $hopIP]

					if { $n1 == $n2 || $n2 == "" } {
						set errDet 1
						incr hop -1
						incr cntr
						if { $cntr == 3 } break
					} else {
						set cntr 0
						set errDet 0
					}

					if { $errDet == 0 } {
						drawLine $n1 $n2
					}
				}

				#User notification
				statusLineGUI "Rouate calculation finished."
			}
		}
	}
}

#****f* editor.tcl/findNode
# NAME
#   findNode -- find node
# SYNOPSIS
#   findNode $ipAddr
# FUNCTION
#   Finds the node with the specified IP address.
# INPUTS
#   * ipAddr -- IP address
#****
proc findNode { ipAddr } {
	global main_canvas_elem

	#Get list of all network layer nodes
	set i 0
	set nodeList {}
	foreach obj [$main_canvas_elem find withtag node] {
		set node_id [lindex [$main_canvas_elem gettags $obj] 1]
		if { [invokeNodeProc $node_id "netlayer"] == "NETWORK" } {
			lappend nodeList $node_id
			incr i
		}
	}

	set nodesNum $i
	#Find node with specified IP address
	for { set j 0 } { $j < $nodesNum } { incr j } {
		set node_id [lindex $nodeList $j]
		set ifaces [lsort -dictionary [ifcList $node_id]]
		foreach iface_id $ifaces {
			set ip [lindex [getIfcIPv4addrs $node_id $iface_id] 0]
			set slashPlace [string first "/" $ip]
			set addr [string range $ip 0 [expr $slashPlace-1]]
			if { $addr == $ipAddr } {
				return $node_id
			}
		}
	}
}

#****f* editor.tcl/drawLine
# NAME
#   drawLine -- draw line
# SYNOPSIS
#   drawLine $node1_id $node2_id
# FUNCTION
#   Draws the line between two nodes.
# INPUTS
#   * node1_id -- first node
#   * node2_id -- second node
#****
proc drawLine { node1_id node2_id } {
	global main_canvas_elem

	lassign [getNodeCoords $node1_id] x1 y1
	lassign [getNodeCoords $node2_id] x2 y2
	$main_canvas_elem create line $x1 $y1 $x2 $y2 -fill green \
		-width 3 -tags "route"

	raiseAll
	after 5 { set t 1 }
	vwait t
}
