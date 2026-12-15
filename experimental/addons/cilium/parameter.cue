parameter: {
	// +usage=The namespace Cilium runs in, where the addon's check looks for its agent DaemonSet, cilium. Default: kube-system, where Cilium's own install puts it
	// +ui:label=Cilium Namespace
	// +ui:placeholder=kube-system
	ciliumNamespace: *"kube-system" | string & =~"^[a-z0-9]([-a-z0-9]{0,61}[a-z0-9])?$"
	// +usage=The clusters to check for Cilium before the definitions are released. Policies work on any cluster that runs Cilium 1.18 or later; an Application placed on one without it fails at dispatch. Default: local, the hub
	// +ui:label=Clusters
	// +ui:optionsFrom=clusters
	clusters?: [...string]
}
