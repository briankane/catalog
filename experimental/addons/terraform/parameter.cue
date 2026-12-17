parameter: {
	// +usage=terraform-controller chart version, from KubeVela's chart repository. Exact only: the CRDs Job applies one release's CRDs. 0.9.0 or later, the line KubeVela 1.12 builds against
	// +ui:label=Terraform Controller Chart Version
	// +ui:placeholder=0.9.1
	// +ui:optionsFrom=chart:https://kubevela.github.io/charts/terraform-controller
	version: *"0.9.1" | string
	// +usage=What runs Terraform in each Job. terraform-1.1 runs Terraform 1.1.9, as the chart does. terraform-1.5 runs Terraform 1.5.5, the last under the MPL. opentofu runs OpenTofu 1.13.9 with terraform linked to tofu, from a runner image still in alpha. Both Terraform images are amd64 only: on arm64 nodes pick opentofu, or on a mixed cluster set Job Node Selector to kubernetes.io/arch: amd64. One way only: going back, OpenTofu to Terraform or 1.5 to 1.1, is refused, since an older release isn't promised to read state a newer one wrote. A Configuration picks up the change at its next apply. Default: terraform-1.1
	// +ui:label=Runner
	// +ui:optionLabel=terraform-1.1:Terraform 1.1
	// +ui:optionLabel=terraform-1.5:Terraform 1.5
	// +ui:optionLabel=opentofu:OpenTofu 1.13
	runner: *"terraform-1.1" | "terraform-1.5" | "opentofu"
	// +usage=Your own runner image, over Runner, such as one with the providers built in for a cluster with no internet. It must have terraform on its PATH. Never compared with the last one, so it is also the deliberate way back to an older runner
	// +ui:advanced
	// +ui:label=Runner Image
	// +ui:placeholder=registry.example.com/docker-terraform:1.3.0
	runnerImage?: =~"^[^\\s]+$"
	// +usage=Namespace every Terraform Job runs in, beside the Secret holding its Provider's credentials. Unset, each Configuration's Jobs run in its own namespace, so anyone who can read Secrets there can read the credentials. Set, any git, registry or .terraformrc Secret or ConfigMap a Configuration names must be in this namespace too. Once set it can move to another namespace but can't be unset: terraform-controller can't go back
	// +ui:advanced
	// +ui:section=Terraform Jobs
	// +ui:label=Job Namespace
	// +ui:placeholder=vela-system
	jobNamespace?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?$"
	// +usage=Node labels the Terraform Jobs' pods must match, such as kubernetes.io/arch: amd64 for the Terraform runners on a cluster with arm64 nodes too
	// +ui:section=Terraform Jobs
	// +ui:label=Job Node Selector
	jobNodeSelector?: [string]: string
	// +usage=CPU and memory for each Terraform Job's pod, not for the controller. Default: 250m CPU and 250Mi memory requested, 500m and 500Mi limits
	// +ui:section=Terraform Jobs
	// +ui:label=Job Resources
	jobResources?: {
		// +usage=What each Job's pod is guaranteed
		// +ui:label=Requests
		requests?: {
			// +usage=CPU, in cores or millicores. Default: 250m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory. Default: 250Mi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
		// +usage=The most each Job's pod may use
		// +ui:label=Limits
		limits?: {
			// +usage=CPU, in cores or millicores. Default: 500m
			// +ui:label=CPU
			// +ui:type=CPU
			cpu?: string & =~"^[0-9]+(\\.[0-9]+)?m?$" | number & >=0
			// +usage=Memory. Default: 500Mi
			// +ui:label=Memory
			// +ui:type=Memory
			memory?: string & =~"^[0-9]+(\\.[0-9]+)?([KMGTPE]i|[kMGTPE])?$"
		}
	}
	// +usage=Retries of a failed Terraform Job's pod before the Job gives up. Default: no limit, so an apply that fails keeps retrying until its HCL or variables change
	// +ui:advanced
	// +ui:section=Terraform Jobs
	// +ui:label=Job Backoff Limit
	jobBackoffLimit?: int & >=0
	// +usage=Registry to pull every image from instead of Docker Hub, such as a mirror holding oamdev/terraform-controller, oamdev/docker-terraform, alpine/git and busybox. Digests are kept, so the mirror must keep them too. Your own Runner Image is left as written
	// +ui:advanced
	// +ui:label=Image Registry
	// +ui:placeholder=registry.example.com/mirror
	imageRegistry?: =~"^[^\\s/]+(/[^\\s]*)?$"
	// +usage=Where the CRDs Job downloads terraform-controller's CRDs from: a mirror of its GitHub repository's raw files, holding v(version)/chart/crds/ for the chart version. Default: GitHub
	// +ui:advanced
	// +ui:label=CRDs URL
	// +ui:placeholder=https://raw.githubusercontent.com/kubevela/terraform-controller
	crdsURL: *"https://raw.githubusercontent.com/kubevela/terraform-controller" | =~"^https?://[^\\s]+$"
	// +usage=Clusters to run terraform-controller on. Default: the hub alone. An Application placing a Configuration on another cluster needs the controller there
	// +ui:advanced
	// +ui:optionsFrom=clusters
	// +ui:label=Clusters
	clusters?: [...string]
	// +usage=Ignored since 2.0.0. The CRDs Job applies terraform-controller's CRDs on every install and upgrade
	// +ui:hidden
	upgradeCRD?: bool
	// --- shared install parameters: synced from hack/addon-install/parameter.cue, do not edit ---
// +usage=Install the chart. Set false for the definitions alone, beside a tool you already run another way
// +ui:advanced
// +ui:section=Install
// +ui:label=Install the Chart
chartInstall: *true | bool
// +usage=What installs the chart: vela (the built-in helmchart component, the default), flux (a HelmRelease; needs the fluxcd addon 4.0.0 or later, Flux 2.3 or later) or argo (an Argo CD Application; needs the argocd addon 1.0.0 or later, Argo CD 3.1 or later). Changing it on a running addon hands the release to the new installer in place: the one being left lets go first, so nothing is deleted or restarted
// +ui:advanced
// +ui:section=Install
// +ui:label=Install With
installWith: *"vela" | "flux" | "argo"
// +usage=Helm release to install or take over, if not the addon's own name. Upgrading from an addon that installed through the fluxcd addon, name its release after its namespace and the addon, joined by a hyphen, such as cert-manager-cert-manager for cert-manager in its default namespace. Refused on an addon that installs more than one chart, whose releases keep their charts' names
// +ui:advanced
// +ui:section=Install
// +ui:label=Release Name
releaseName?: =~"^[a-z0-9]([-a-z0-9]*[a-z0-9])?(\\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*$" & =~"^.{1,53}$"
// +usage=Install the chart from a mirror of its repository
// +ui:advanced
// +ui:section=Install
// +ui:label=Chart Override
chart?: {
	// +usage=Chart repository to install from instead of the chart's own, such as a mirror
	// +ui:label=Repository URL
	// +ui:placeholder=https://charts.example.com/mirror
	repoURL?: string
}
// +usage=Free-form override of the chart's values, applied over what the parameters above set. On an addon that installs more than one chart, keyed by chart name. Nothing checks them, so use it at your own risk
// +ui:hidden
// +ui:label=Overrides
values?: {...}
	// --- end shared install parameters ---
	// --- migrations: generated by hack/addon-migrate/sync.sh from migrations/, do not edit ---
	// +usage=What an upgrade does about what an earlier version left behind. Its checks always run; its migrations, which change things, only when enabled
	// +ui:advanced
	// +ui:section=Upgrade
	// +ui:label=Migrations
	migration: {
		// +usage=Run the migrations an upgrade needs, such as taking over a release an earlier version installed
		// +ui:label=Run Migrations
		enabled: *false | bool
		// +usage=ConfigMaps in vela-system holding migrations of your own, labelled addons.oam.dev/migrations-for: terraform
		// +ui:label=Your Migrations
		// +ui:advanced
		attach?: [...string]
		// +usage=Image that runs the migrations and guards, such as a mirror's copy of ghcr.io/kubevela/addon-migrate
		// +ui:label=Image
		// +ui:advanced
		image?: string
		// +usage=Takes over the release the 1.1.3 addon installed with Flux, so the chart upgrades it in place, by suspending the 1.1.3 HelmRelease and recording its release. It runs unless switched off here
		// +ui:label=Take Over 1.x
		"takeover-1x": *true | bool
	}
	// A field after migration, so the end marker below is no field's trailing comment, which joins its help.
	_migrationEnd: true
	// --- end migrations ---
}
