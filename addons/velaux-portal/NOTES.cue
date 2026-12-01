_join: *"""
	    Hubs join it with the velaux addon's portal parameter, using a join token from the portal's Manage Hubs page.
	""" | string
if parameter["localHub"] != _|_ if parameter["localHub"] {
	_join: """
	    The velaux addon on this cluster joins it with joinLocalPortal=true: the portal keeps a join token for it.
	    Hubs on other clusters join with the velaux addon's portal parameter, using a join token from the portal's Manage Hubs page.
	"""
}

info: """
	    To open the Global Portal directly by port-forward:

	    vela port-forward -n vela-system addon-velaux-portal 8000:8000

	""" + "\n" + _join
notes: (info)
