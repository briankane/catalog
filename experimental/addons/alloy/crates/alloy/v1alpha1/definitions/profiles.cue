profiles: {
	type:        "trait"
	description: "Has the alloy addon's agents pull the component's pprof profiles into Pyroscope, by annotating its pods. Installed when the addon runs profiles."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps"]
		// The annotations are on the pod template, so the pods roll.
		podDisruptive: true
		// The trait writes nothing of its own, so it can't see the scrapes: the Alloy UI's pyroscope.scrape components list them.
		status: {
			customStatus: #"""
				import "strings"

				message: "Profiles \(strings.Join(*parameter.types | ["cpu", "memory"], ", ")) pulled from :\(parameter.port) by the Alloy on each pod's node"
				"""#
			details: #"""
				import "strings"

				types: strings.Join(*parameter.types | ["cpu", "memory"], ",")
				port:  "\(parameter.port)"
				"""#
		}
	}
}

template: {
	errs: [if len(parameter.types) == 0 {"types names no profile type: name at least one, such as cpu"}]

	patch: spec: template: metadata: annotations: {
		for t in parameter.types {
			"profiles.grafana.com/\(t).scrape": "true"
			"profiles.grafana.com/\(t).port":   "\(parameter.port)"
		}
	}

	parameter: {
		// +usage=Profile types to pull, from the pprof endpoints a Go app serves under /debug/pprof: cpu, memory, goroutine, block, mutex, or fgprof for an app serving /debug/fgprof
		// +ui:label=Types
		types: *["cpu", "memory"] | [..."cpu" | "memory" | "goroutine" | "block" | "mutex" | "fgprof"]
		// +usage=Port the app serves pprof on, such as 6060
		// +ui:label=Port
		// +ui:placeholder=6060
		port: int & >=1 & <=65535
	}
}
