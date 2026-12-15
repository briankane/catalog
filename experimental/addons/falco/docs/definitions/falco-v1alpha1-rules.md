The component puts Falco rules of your own on every node Falco runs on: written inline as rules, lists and macros,
pulled from an OCI artifact the way falcoctl publishes them, or read from a ConfigMap. It can also turn off upstream
rules by name with `disable`. It writes one Rulesfile into the falco addon's namespace, which the Falco Operator
installs beside Falco's own rules, and Falco reloads within seconds.

Falco loads rules files in `priority` order, lower first. The addon's default rules load at 50 to 52 and exceptions
at 80, so a Rulesfile at the default 60 can use Falco's macros and lists, and override its rules. Inline rules carry
`required_engine_version` (`requiredEngineVersion`, 0.62.0 by default) and need the container plugin, as the default
rules do: the operator holds the file back from a Falco that can't take it, and from a new Falco pod until the default
rules are in.

A `disable` entry must name a rule that's loaded, as must any rule you override. Naming one that isn't makes Falco
refuse the whole set it's reloading: it keeps running on the rules it had, and the file, and any change after it,
waits until you fix it. The component's health can't tell you so, because the operator reports that the file is on
every node, not that Falco took it. Check Falco's log for `hot restart failure` after a change.

It's healthy once every Falco node has the file. A rule needing a newer Falco shows the operator's reason instead, such
as `requires engine_version_semver >= 99.0.0 but Falco reports 0.65.0`. Its details give the Rulesfile, its load order
and the operator's reason.

## Example

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: falco-rules
  namespace: platform
spec:
  components:
    - name: packages
      type: falco/v1alpha1/rules
      properties:
        lists:
          - name: package_managers
            items: [apt, apt-get, apk, yum, dnf, pip]
        rules:
          - name: Package manager in container
            description: Someone installed a package in a running container, rather than in its image
            condition: spawned_process and container and proc.name in (package_managers)
            output: Package manager run in a container (command=%proc.cmdline container=%container.name ns=%k8s.ns.name)
            priority: WARNING
            tags: [container, mitre_persistence]
        disable:
          - Contact K8S API Server From Container
```
