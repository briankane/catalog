"signed-images": {
	type:        "trait"
	alias:       "Signed Images"
	description: "Marks the component's workload and pods for an image policy that applies to opted-in workloads, so policy-controller admits them only with the signatures that policy asks for."
	attributes: {
		appliesToWorkloads: ["deployments.apps", "statefulsets.apps", "daemonsets.apps", "jobs.batch", "cronjobs.batch"]
		// The label is on the pod template, so pods restart to take it.
		podDisruptive: true
		// A trait's status sees only its own outputs, not the pods it patches, so whether a policy of that name exists or
		// passed shows in the pods themselves: a pod it refuses never starts, and the workload's events say why.
		status: {
			customStatus: #"""
				message: "Pods checked against image policy \(parameter.policy)"
				"""#
			details: #"""
				policy: parameter.policy
				"""#
		}
	}
}

template: {
	let Label = {"sigstore.oam.dev/policy": parameter.policy}
	let Cron = context.output.kind == "CronJob"
	patch: {
		metadata: labels: Label
		if Cron {
			spec: jobTemplate: {
				metadata: labels: Label
				spec: template: metadata: labels: Label
			}
		}
		if !Cron {spec: template: metadata: labels: Label}
	}

	parameter: {
		// +usage=The image policy to check the pods against: the name of an image-policy component with appliesTo opted-in, from your platform team
		// +ui:label=Image Policy
		// +ui:placeholder=platform-signed
		policy: =~"^[a-z0-9]([-.a-z0-9]*[a-z0-9])?$" & =~"^.{1,63}$"
	}
}
