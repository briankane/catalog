import "list"

"agent-inject": {
	type:        "trait"
	description: "Writes secrets from OpenBao into the component's pods as files under /vault/secrets, through the agent the addon's injector adds to each pod: from the namespace's own folder by key, or from any path a role of yours may read."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		podDisruptive: true
		// A trait's status sees only its own outputs, not the pods it patches, so it says what it asked for.
		status: {
			// parameter here is as written, without its defaults.
			customStatus: #"""
				_n: len(*parameter.secrets | [])
				_when: [if *parameter.initOnly | false {", before the app starts"}, ""][0]
				message: "Injects \(_n) secret\([if _n == 1 {""}, "s"][0]) into /vault/secrets as role \(*parameter.role | "apps")\(_when)"
				"""#
			details: #"""
				role: *parameter.role | "apps"
				for s in *parameter.secrets | [] if s.key != _|_ {"\(s.name)": "key \(s.key) in the namespace's folder"}
				for s in *parameter.secrets | [] if s.key == _|_ if s.path != _|_ {"\(s.name)": "path \(s.path)"}
				"""#
		}
	}
}

template: {
	// The injector is vault-k8s, which reads the vault.hashicorp.com annotations.
	let Prefix = "vault.hashicorp.com"
	let Kind = context.output.kind
	_annotations: {
		"\(Prefix)/agent-inject": "true"
		"\(Prefix)/role":         parameter.role
		"\(Prefix)/auth-path":    parameter.authPath
		// A Job's pod ends when its containers do, so an agent left running beside them would hold it open.
		if parameter.initOnly || Kind == "Job" || Kind == "CronJob" {"\(Prefix)/agent-pre-populate-only": "true"}
		for s in parameter.secrets {
			if s.key != _|_ {"\(Prefix)/agent-inject-secret-\(s.name)": "secret/data/apps/\(context.namespace)/\(s.key)"}
			if s.key == _|_ if s.path != _|_ {"\(Prefix)/agent-inject-secret-\(s.name)": s.path}
			if s.template != _|_ {"\(Prefix)/agent-inject-template-\(s.name)": s.template}
		}
	}
	_pod: metadata: annotations: _annotations

	patch: spec: {
		if context.output.spec.template != _|_ {template: _pod}
		if context.output.spec.jobTemplate != _|_ {jobTemplate: spec: template: _pod}
	}

	errs: [
		for s in parameter.secrets if s.key != _|_ && s.path != _|_ {"secret \(s.name) has both key and path: give one"},
		for s in parameter.secrets if s.key == _|_ && s.path == _|_ {"secret \(s.name) has neither key nor path: give one"},
		for i, s in parameter.secrets for j, o in parameter.secrets if j < i && o.name == s.name {"secret \(s.name) is named twice: give each file one entry"},
	]

	parameter: {
		// +usage=The secrets to write, each to a file of its name under /vault/secrets
		// +ui:label=Secrets
		// +ui:rowKey=name
		// +ui:itemLabel=name
		secrets: list.MinItems(1) & [...{
			// +usage=The file's name under /vault/secrets
			// +ui:label=Name
			// +ui:placeholder=db
			name: =~"^[A-Za-z0-9_][A-Za-z0-9_.-]*$"
			// +usage=The secret's key within the namespace's own folder, secret/apps/ followed by the namespace, such as db or payments/stripe. What role apps may read. Give key or path
			// +ui:label=Key
			// +ui:placeholder=db
			key?: =~"^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$"
			// +usage=The secret's full API path, such as secret/data/shared/db, for a role of your own that may read it. Give key or path
			// +ui:advanced
			// +ui:label=Path
			// +ui:placeholder=secret/data/shared/db
			path?: =~"^[^\\s]+$"
			// +usage=How the file is written, as Consul Template text over the secret. Default: the secret's data as key: value lines. The guide has examples
			// +ui:advanced
			// +ui:label=Template
			// +ui:type=TextArea
			template?: string
		}]
		// +usage=The OpenBao role the pods sign in as with their service account. Default: apps, which reads the namespace's own folder
		// +ui:label=Role
		role: *"apps" | =~"^[A-Za-z0-9_.-]+$"
		// +usage=Write the secrets once, before the app starts, and run no agent beside it, so a changed secret reaches the pod only when it restarts. Always so for Jobs and CronJobs
		// +ui:label=Init Only
		initOnly: *false | bool
		// +usage=Where the pods sign in. Default: auth/kubernetes, the addon's own
		// +ui:advanced
		// +ui:label=Auth Path
		authPath: *"auth/kubernetes" | =~"^auth/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$"
	}
}
