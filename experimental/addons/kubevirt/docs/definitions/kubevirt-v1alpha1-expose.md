The trait puts a Service in front of a `kubevirt/v1alpha1/vm`, selecting the VM's pod by the label KubeVirt gives it,
`vm.kubevirt.io/name`. KubeVela's own `expose` trait finds its pods through a Deployment or StatefulSet, so it can't
serve a VM.

`type` is `ClusterIP` by default, reachable inside the cluster only. `NodePort` adds a port on every node, and
`LoadBalancer` an address of its own: both put the VM's ports on the network, so a guest's SSH there must take keys,
never passwords. Each port goes to the same port in the guest unless `targetPort` says otherwise.

The trait is healthy once the Service exists, or, for a load balancer, once it has an address. Its message names the
ports, with the node port for each where there is one, and the load balancer's address.

## Example

SSH to a VM on every node's address, on the node port Kubernetes picks:

```yaml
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
```
