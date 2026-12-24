#
# Copyright 2005-2013 University of Zagreb.
#
# Redistribution and use in source and binary forms, with or without
# modification, are permitted provided that the following conditions
# are met:
# 1. Redistributions of source code must retain the above copyright
#    notice, this list of conditions and the following disclaimer.
# 2. Redistributions in binary form must reproduce the above copyright
#    notice, this list of conditions and the following disclaimer in the
#    documentation and/or other materials provided with the distribution.
#
# THIS SOFTWARE IS PROVIDED BY AUTHOR AND CONTRIBUTORS ``AS IS'' AND
# ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
# IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
# ARE DISCLAIMED.  IN NO EVENT SHALL AUTHOR OR CONTRIBUTORS BE LIABLE
# FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
# DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
# OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
# HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
# LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
# OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
# SUCH DAMAGE.
#

set MODULE nspawn

namespace eval ${MODULE}::gui {
	namespace import ::genericL3::gui::*
	namespace export *

	proc toolbarIconDescr {} {
		return "Systemd-nspawn"
	}

	proc icon { size } {
		global ROOTDIR LIBDIR

		switch $size {
			normal {
				return $ROOTDIR/$LIBDIR/custom_nodes/icons/normal/nspawn.gif
			}
			small {
				return $ROOTDIR/$LIBDIR/custom_nodes/icons/small/nspawn.gif
			}
			toolbar {
				return $ROOTDIR/$LIBDIR/custom_nodes/icons/tiny/nspawn.gif
			}
		}
	}

	proc configGUI { node_id } {
		::netns::gui::configGUI $node_id ::nspawn::gui::configGUI_nspawnOptions
	}

	proc configGUI_nspawnOptions { wi node_id } {
		global guielements node_cfg
		variable boot_systemd
		variable ephemeral
		variable nested_docker
		variable privileged

		set boot_systemd [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_boot_systemd"]]
		ttk::checkbutton $wi.boot_systemd -text "Boot systemd" -variable ::nspawn::gui::boot_systemd
		pack $wi.boot_systemd -anchor w -padx 8 -pady 4

		set ephemeral [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_ephemeral"]]
		ttk::checkbutton $wi.ephemeral -text "Use disk-backed snapshot" -variable ::nspawn::gui::ephemeral
		pack $wi.ephemeral -anchor w -padx 8 -pady 4

		set nested_docker [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_nested_docker"]]
		ttk::checkbutton $wi.nested_docker -text "Allow nested Docker" -variable ::nspawn::gui::nested_docker
		pack $wi.nested_docker -anchor w -padx 8 -pady 4

		set privileged [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_privileged"]]
		ttk::checkbutton $wi.privileged -text "Privileged test mode" -variable ::nspawn::gui::privileged
		pack $wi.privileged -anchor w -padx 8 -pady 4

		lappend guielements ::nspawn::gui::configGUI_nspawnOptions
	}

	proc configGUI_nspawnOptionsApply { wi node_id } {
		global changed node_cfg
		variable boot_systemd
		variable ephemeral
		variable nested_docker
		variable privileged

		if { $boot_systemd != [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_boot_systemd"]] } {
			set node_cfg [_setNodeGenericOptions $node_cfg "nspawn_boot_systemd" $boot_systemd]
			set changed 1
		}

		if { $ephemeral != [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_ephemeral"]] } {
			set node_cfg [_setNodeGenericOptions $node_cfg "nspawn_ephemeral" $ephemeral]
			set changed 1
		}

		if { $nested_docker != [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_nested_docker"]] } {
			set node_cfg [_setNodeGenericOptions $node_cfg "nspawn_nested_docker" $nested_docker]
			set changed 1
		}

		if { $privileged != [string is true -strict [_getNodeGenericOptions $node_cfg "nspawn_privileged"]] } {
			set node_cfg [_setNodeGenericOptions $node_cfg "nspawn_privileged" $privileged]
			set changed 1
		}
	}
}
