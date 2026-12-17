// Each case renders the YAML its docs page shows, character for character: change the two together.

import (
	"encoding/yaml"
	"strings"
	"vela/test"
)

_comp: {
	_page:      _
	_i:         *0 | int
	_c:         _page.spec.components[_i]
	definition: "../crates/kubevirt/v1alpha1/definitions/" + strings.TrimPrefix(_c.type, "kubevirt/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	parameter: _c.properties
}

_trait: {
	_page:      _
	_c:         _page.spec.components[0]
	_t:         _c.traits[0]
	definition: "../crates/kubevirt/v1alpha1/definitions/" + strings.TrimPrefix(_t.type, "kubevirt/v1alpha1/")
	context: {name: _c.name, namespace: _page.metadata.namespace}
	workload: {apiVersion: "kubevirt.io/v1", kind: "VirtualMachine", metadata: name: _c.name}
	parameter: _t.properties
}

_vmPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cirros
	  namespace: vms
	spec:
	  components:
	    - name: cirros
	      type: kubevirt/v1alpha1/vm
	      properties:
	        size:
	          instancetype:
	            name: u1.nano
	        preference:
	          name: cirros
	        boot:
	          containerDisk:
	            image: quay.io/kubevirt/cirros-container-disk-demo:v1.10.0
	      traits:
	        - type: kubevirt/v1alpha1/expose
	          properties:
	            type: NodePort
	            ports:
	              - port: 22
	"""#)

_vmBuildBoxPage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: build-box
	  namespace: vms
	spec:
	  components:
	    - name: build-box
	      type: kubevirt/v1alpha1/vm
	      properties:
	        size:
	          instancetype:
	            name: u1.medium
	        preference:
	          name: fedora
	        boot:
	          dataSource:
	            name: fedora
	            namespace: images
	            size: 30Gi
	        disks:
	          - name: data
	            size: 50Gi
	        cloudInit:
	          userDataSecret: build-box-init
	        sshKeys:
	          - secret: build-box-ssh
	"""#)

_dataVolumePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: disks
	  namespace: vms
	spec:
	  components:
	    - name: fedora-root
	      type: kubevirt/v1alpha1/data-volume
	      properties:
	        source:
	          registry:
	            url: docker://quay.io/containerdisks/fedora:42
	        size: 10Gi
	"""#)

_goldenImagePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: images
	  namespace: images
	spec:
	  components:
	    - name: fedora
	      type: kubevirt/v1alpha1/golden-image
	      properties:
	        registry: docker://quay.io/containerdisks/fedora:latest
	        size: 10Gi
	"""#)

_exposePage: yaml.Unmarshal(#"""
	apiVersion: core.oam.dev/v1beta1
	kind: Application
	metadata:
	  name: cirros
	  namespace: vms
	spec:
	  components:
	    - name: cirros
	      type: kubevirt/v1alpha1/vm
	      properties:
	        size:
	          instancetype:
	            name: u1.nano
	        boot:
	          containerDisk:
	            image: quay.io/kubevirt/cirros-container-disk-demo:v1.10.0
	      traits:
	        - type: kubevirt/v1alpha1/expose
	          properties:
	            type: NodePort
	            ports:
	              - port: 22
	"""#)

"vm page: cirros from a container disk, u1.nano, cirros preference": test.#ComponentRender & _comp & {
	_page: _vmPage
	expect: output: spec: {
		instancetype: {name: "u1.nano", kind: "VirtualMachineClusterInstancetype"}
		preference: {name: "cirros", kind: "VirtualMachineClusterPreference"}
		template: spec: volumes: [{name: "rootdisk", containerDisk: image: "quay.io/kubevirt/cirros-container-disk-demo:v1.10.0"}] @exact()
	}
}

"vm page: cirros's SSH on a node port": test.#TraitRender & _trait & {
	_page: _vmPage
	expect: outputs: service: spec: {type: "NodePort", selector: "vm.kubevirt.io/name": "cirros", ports: [{port: 22, targetPort: 22}] @exact()}
}

"vm page: build-box cloned from the images namespace's fedora, with a data disk and its Secrets": test.#ComponentRender & _comp & {
	_page: _vmBuildBoxPage
	expect: output: spec: {
		dataVolumeTemplates: [
			{metadata: name: "build-box-rootdisk", spec: sourceRef: {kind: "DataSource", name: "fedora", namespace: "images"}},
			{metadata: name: "build-box-data", spec: storage: resources: requests: storage: "50Gi"},
		] @exact()
		template: spec: {
			volumes: [{name: "rootdisk"}, {name: "data"}, {name: "cloudinitdisk", cloudInitNoCloud: {secretRef: name: "build-box-init"} @exact()}] @exact()
			accessCredentials: [{sshPublicKey: source: secret: secretName: "build-box-ssh"}] @exact()
		}
	}
}

"data-volume page: fedora imported from a registry": test.#ComponentRender & _comp & {
	_page: _dataVolumePage
	expect: output: spec: {
		source: {registry: url: "docker://quay.io/containerdisks/fedora:42"} @exact()
		storage: resources: requests: storage: "10Gi"
	}
}

"golden-image page: fedora, nightly, in images": test.#ComponentRender & _comp & {
	_page: _goldenImagePage
	expect: output: spec: {managedDataSource: "fedora", schedule: "0 3 * * *", template: spec: source: registry: url: "docker://quay.io/containerdisks/fedora:latest"}
}

"expose page: SSH on a node port": test.#TraitRender & _trait & {
	_page: _exposePage
	expect: outputs: service: spec: {type: "NodePort", ports: [{port: 22, name: "tcp-22"}] @exact()}
}

"expose page: the VM under it renders too": test.#ComponentRender & _comp & {
	_page: _exposePage
	expect: output: spec: instancetype: name: "u1.nano"
}
