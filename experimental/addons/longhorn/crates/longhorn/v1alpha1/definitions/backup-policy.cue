import "list"


"backup-policy": {
	type:        "trait"
	description: "Puts the component's claims under Longhorn recurring jobs, by labelling them: claims a StatefulSet makes from its templates, and claims the storage or longhorn/v1alpha1/volume trait makes, named in claims."
	attributes: {
		appliesToWorkloads: ["*"]
		podDisruptive: false
		// A trait's status sees only its own outputs, not the claims it labels, so whether a backup worked shows on the
		// Longhorn volume.
		status: {
			customStatus: #"""
				$n: len(parameter.recurringJobs)
				message: [
					if $n > 1 {"Labelled for \($n) recurring jobs or groups, first \(parameter.recurringJobs[0].name)"},
					"Labelled for recurring job \(parameter.recurringJobs[0].name)",
				][0]
				"""#
			details: #"""
				jobs: len(parameter.recurringJobs)
				first: parameter.recurringJobs[0].name
				"""#
		}
	}
}

template: {
	parameter: {
		// +usage=Recurring jobs or groups the claims run, by name, as the recurring-job component names them
		// +ui:label=Recurring Jobs
		// +ui:rowKey=name
		recurringJobs: list.MinItems(1) & [...{
			// +usage=The recurring job, or with group, the group
			// +ui:label=Name
			name: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
			// +usage=Name a group of recurring jobs rather than one
			// +ui:label=Group
			group: *false | bool
		}]
		// +usage=Claims the component's storage or longhorn/v1alpha1/volume trait makes, by claim name, listed after it. A StatefulSet's claim templates are labelled without being named
		// +ui:label=Claims
		claims?: [...=~"^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$"]
	}

	// Longhorn copies a claim's recurring-job labels onto its volume once the claim says it is the source of them.
	_labels: {
		"recurring-job.longhorn.io/source": "enabled"
		for j in parameter.recurringJobs {
			if j.group {"recurring-job-group.longhorn.io/\(j.name)": "enabled"}
			if !j.group {"recurring-job.longhorn.io/\(j.name)": "enabled"}
		}
	}

	if context.output.spec.volumeClaimTemplates != _|_ {
		patch: spec: volumeClaimTemplates: [for t in context.output.spec.volumeClaimTemplates {metadata: labels: _labels}]
	}
	patchOutputs: {
		if parameter.claims != _|_ for c in parameter.claims {
			"pvc-\(c)": metadata: labels: _labels
		}
	}

	errs: [
		if parameter.claims == _|_ if context.output.spec.volumeClaimTemplates == _|_ {
			"the component's \(context.output.kind) has no claim templates: name the claims its storage or volume trait makes in claims"
		},
		for i, j in parameter.recurringJobs for k, x in parameter.recurringJobs if k > i if j.name == x.name if j.group == x.group {"recurringJobs lists \(j.name) twice"},
	]
}
