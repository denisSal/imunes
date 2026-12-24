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
registerModule $MODULE "linux"

namespace eval $MODULE {
	namespace import ::genericL3::*
	namespace export *

	variable vroot /var/lib/machines/debian

	proc namingBase {} {
		return "nspawn"
	}

	proc getLeaderPid { private_ns } {
		if {
			[catch { rexec timeout --kill-after=1s 2s machinectl show --property=Leader --value $private_ns } pid] ||
			! [string is integer -strict $pid] || $pid <= 0
		} {
			return ""
		}

		return $pid
	}

	proc getExecCommand { eid node_id { flags "" } } {
		set private_ns [getPrivateNs $eid $node_id]
		set pid [getLeaderPid $private_ns]
		if { $pid == "" } {
			return "false"
		}

		set os_cmd "nsenter --target=$pid --all --root --wd --"
		if { "-it" in $flags || "-i" in $flags } {
			# Track consoles separately so they can be closed before guest teardown.
			set scope "imunes-$private_ns-console-[pid]-[clock clicks].scope"
			set os_cmd "systemd-run --scope --quiet --collect --unit=$scope -- $os_cmd"
		}

		if { "-d" in $flags } {
			append os_cmd " setsid --fork --"
		}

		return $os_cmd
	}

	proc getHostNodePath { eid node_id node_path } {
		set private_ns [getPrivateNs $eid $node_id]
		set pid [getLeaderPid $private_ns]
		if { $pid == "" } {
			return ""
		}

		return "/proc/$pid/root/[string trimleft $node_path /]"
	}

	proc checkNodePrerequisites { eid node_id } {
		variable vroot

		if { ! [isOk "test -x $vroot/bin/sleep && test -x $vroot/usr/bin/setsid"] } {
			addStateNode $node_id "error"
			setStateErrorMsgNode $node_id "The nspawn root '$vroot' must contain /bin/sleep and /usr/bin/setsid."

			return false
		}

		if {
			[string is true -strict [getNodeGenericOptions $node_id "nspawn_boot_systemd"]] &&
			! [isOk test -x $vroot/lib/systemd/systemd]
		} {
			addStateNode $node_id "error"
			setStateErrorMsgNode $node_id "Booting systemd requires /lib/systemd/systemd in the nspawn root '$vroot'."

			return false
		}

		if { ! [isOk "command -v systemd-nspawn >/dev/null && command -v nsenter >/dev/null && timeout --kill-after=1s 2s machinectl list --no-pager >/dev/null"] } {
			addStateNode $node_id "error"
			setStateErrorMsgNode $node_id "The nspawn node requires systemd-nspawn, nsenter, and a running systemd-machined on the execution host."

			return false
		}

		return [::genericL3::checkNodePrerequisites $eid $node_id "systemd-nspawn container"]
	}

	proc nodeCreate { eid node_id } {
		variable vroot

		addStateNode $node_id "node_creating"

		set private_ns [getPrivateNs $eid $node_id]
		set runtime_dir [getVrootDir]/$eid/$node_id
		set hostname [string map [list ' {'\''}] [getNodeName $node_id]]

		if { [string is true -strict [getNodeGenericOptions $node_id "nspawn_boot_systemd"]] } {
			set init_args "--boot"
		} else {
			set init_args "--as-pid2 /bin/sleep infinity"
		}

		if { [string is true -strict [getNodeGenericOptions $node_id "nspawn_ephemeral"]] } {
			set root_mode "--ephemeral"
		} else {
			set root_mode "--volatile=overlay"
		}

		set capabilities "CAP_NET_ADMIN,CAP_NET_RAW"
		set nspawn_args ""
		set service_args ""
		if { [string is true -strict [getNodeGenericOptions $node_id "nspawn_privileged"]] } {
			set capabilities "all"
			set nspawn_args "--private-users=no"
			set service_args "--setenv=SYSTEMD_SECCOMP=0 --setenv=SYSTEMD_NSPAWN_API_VFS_WRITABLE=yes"
		} elseif { [string is true -strict [getNodeGenericOptions $node_id "nspawn_nested_docker"]] } {
			# runc uses bpf() to manage the cgroup v2 device filter.
			set nspawn_args "--system-call-filter=bpf"
			# Docker configures interface sysctls in its nested network namespaces.
			set service_args "--setenv=SYSTEMD_NSPAWN_API_VFS_WRITABLE=network"
		}

		set cleanup_args ""
		if { [isOk "systemd-nspawn --help | grep -q -- --cleanup"] } {
			# The machine name has no matching image, so cleanup needs the same root as launch.
			set cleanup_cmd "systemd-nspawn --cleanup --directory=$vroot --machine=$private_ns"
			set cleanup_args "--property='ExecStartPre=$cleanup_cmd' --property='ExecStopPost=$cleanup_cmd'"
		}

		# Set the kernel hostname and keep the guest's /etc/hostname consistent with it.
		pipesExec "mkdir -p $runtime_dir && printf '%s\\n' '$hostname' > $runtime_dir/hostname && \
			ip netns add $private_ns && \
			ip -n $private_ns link property add dev lo altname lo0 && \
			ip -n $private_ns link set dev lo up && \
			systemd-run --quiet --collect --unit=imunes-$private_ns \
			--property=Type=notify --property=TimeoutStopSec=5s \
			--property=Delegate=yes --property=KillMode=mixed $cleanup_args $service_args \
			systemd-nspawn --quiet --keep-unit --register=yes --settings=no \
			--directory=$vroot --machine=$private_ns $root_mode \
			--hostname='$hostname' --bind-ro=$runtime_dir/hostname:/etc/hostname \
			--network-namespace-path=/run/netns/$private_ns \
			--capability=$capabilities --resolv-conf=off --link-journal=no \
			--console=pipe $nspawn_args $init_args" "hold"
	}

	proc nodeCreate_check { eid node_id } {
		set private_ns [getPrivateNs $eid $node_id]
		set created [expr { [getLeaderPid $private_ns] != "" }]
		if { $created } {
			removeStateNode $node_id "error"
			if { "node_creating" in [getStateNode $node_id] } {
				setStateErrorMsgNode $node_id ""
			}
		} else {
			addStateNode $node_id "error"
			if { "node_creating" in [getStateNode $node_id] } {
				setStateErrorMsgNode $node_id "Container '$private_ns' did not report a leader PID. Check the journal for imunes-$private_ns.service."
			}
		}

		return $created
	}

	proc nodeNamespaceSetup { eid node_id } {
		# The namespace already exists because nspawn needed it at launch.
		addStateNode $node_id "ns_creating"
	}

	proc nodeLogIfacesCreate { eid node_id ifaces } {
		::genericL3::nodeLogIfacesCreate $eid $node_id $ifaces true
	}

	proc nodeShutdown { eid node_id } {
		set private_ns [getPrivateNs $eid $node_id]
		pipesExec "systemctl kill --signal=KILL 'imunes-$private_ns-console-*.scope' 2>/dev/null || true" "hold"

		# Keep guest processes alive until nspawn stops the container in nodeDestroy.
		::genericL3::nodeShutdown $eid $node_id false
	}

	proc nodeDestroy { eid node_id } {
		addStateNode $node_id "node_destroying"

		set os_cmd [getExecCommand $eid $node_id "-d"]
		runNodeHook $os_cmd "pre-node_destroy"

		set private_ns [getPrivateNs $eid $node_id]
		pipesExec "systemctl stop --no-block imunes-$private_ns.service" "hold"
	}

	proc nodeDestroy_check { eid node_id } {
		set private_ns [getPrivateNs $eid $node_id]
		set unit imunes-$private_ns.service
		if {
			[catch { rexec systemctl show --property=ActiveState --value $unit } state] ||
			$state ni {inactive failed}
		} {
			# Wait for the stop job even if the queued stop has not started yet.
			catch { rexec systemctl stop $unit }
		}

		if { [getLeaderPid $private_ns] != "" } {
			catch { rexec machinectl terminate $private_ns }
		}

		set deadline [expr { [clock milliseconds] + 5000 }]
		while { [clock milliseconds] < $deadline } {
			if {
				! [catch { rexec systemctl show --property=ActiveState --value $unit } state] &&
				$state in {inactive failed} && [getLeaderPid $private_ns] == ""
			} {
				removeStateNode $node_id "error"

				return true
			}

			after 100
		}

		set msg "Timed out waiting for systemd-nspawn container '$private_ns' to stop."
		addStateNode $node_id "error"
		setStateErrorMsgNode $node_id $msg

		return -code error $msg
	}
}
