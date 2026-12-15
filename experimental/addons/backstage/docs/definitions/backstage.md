## Example

The shop, with its front end listed as a website its team owns, with a link to the live site; its API takes what the
Application's annotations say:

```yaml
apiVersion: core.oam.dev/v1beta1
kind: Application
metadata:
  name: shop
  namespace: shop
  annotations:
    backstage.oam.dev/owner: shop-team
spec:
  components:
    - name: frontend
      type: webservice
      properties:
        image: nginx:1.27-alpine
        ports:
          - port: 80
            expose: true
      traits:
        - type: backstage
          properties:
            type: website
            owner: group:default/shop-team
            lifecycle: production
            title: Shop frontend
            description: The shop's web front end.
            tags:
              - shop
              - web
            links:
              - url: https://shop.example.com
                title: Shop
                icon: web
            annotations:
              github.com/project-slug: acme/shop
    - name: api
      type: webservice
      properties:
        image: nginx:1.27-alpine
        ports:
          - port: 80
            expose: true
      dependsOn:
        - frontend
```

Backstage lists the System `shop`, and the Components `shop-frontend`, titled "Shop frontend", and `shop-api`, which
depends on it. The front end's page has the GitHub card for `acme/shop`, the Shop link, and a link to the Application in
VelaUX when the addon's `velauxURL` is set.

## What it does

The trait renders nothing: the backstage addon's connector reads it from the Application. What it doesn't set comes
from the Application: the type from the component's type (`webservice`), the owner from the
`backstage.oam.dev/owner` annotation (else `group:default/kubevela`), the System from the Application itself, and the
lifecycle `default`. Its annotations are added to those taken from the Application and win over them, so
`github.com/project-slug`, `backstage.io/techdocs-ref` and Backstage's other well-known annotations turn on the
matching cards.

A link needs `url`: Backstage refuses the whole entity for a link without one, so the trait does too.

Its status says what it asked for, such as `In Backstage's catalog as website "Shop frontend", owner
group:default/shop-team, system from the Application`, with the type, owner, system and lifecycle in its details. It
can't see Backstage, so the catalog itself is the place to check what Backstage made of it.
