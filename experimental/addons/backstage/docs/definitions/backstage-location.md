## Example

The platform team's Groups, Users and Domain, kept in git beside the component that runs their tooling:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: org-data
  namespace: platform
spec:
  components:
    - name: org
      type: webservice
      properties:
        image: nginx:1.27-alpine
      traits:
        - type: backstage-location
          properties:
            targets:
              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-group.yaml
              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-user.yaml
              - https://raw.githubusercontent.com/kubevela-contrib/backstage-plugin-kubevela/main/examples/backstage-domain.yaml
```

Backstage lists the Location `org-data-org`, and the Group, User and Domain the files hold, within a couple of minutes.

## What it does

The trait renders nothing: the backstage addon's connector reads it from the Application and adds a Location entity
for the component, named `<application>-<component>`, that points Backstage at each target. Backstage reads only from
the hosts it's allowed to: `raw.githubusercontent.com` by default, and any other in the addon's `allowedHosts`. A
target elsewhere shows as a reading error on the Location in Backstage. A private repository needs `GITHUB_TOKEN` in
the addon's credentials Secret.

`type` is how Backstage reads the targets: `url`, the default, for files over HTTP(S).

Its status says how many files Backstage reads from it, such as `Backstage reads 2 catalog files from here, by url`.
