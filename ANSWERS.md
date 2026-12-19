# Migration from ingress-nginx to the Kubernetes Gateway API

With roughly 40 Ingress resources, I would first inventory hosts, paths, TLS secrets, annotations, rewrites, redirects, authentication, timeouts, and protocol-specific behavior. I would create an automated comparison matrix and baseline HTTP probes for status codes, headers, cookies, WebSockets, and latency. The migration should first be tested in a staging environment that mirrors DNS and certificates.

I would install Gateway API CRDs and a supported controller while leaving ingress-nginx as the production path. I would define a shared `Gateway`, least-privilege `HTTPRoute` resources, and `ReferenceGrant` objects for cross-namespace TLS or routing dependencies. I would migrate one low-risk route first and validate host matching, path precedence, TLS/SNI, rewrites, redirects, and traffic policies.

Cutover would be canary-based. DNS or weighted load balancing could send a small percentage of traffic to the Gateway API while retaining the Ingress weight. Metrics, logs, and synthetic probes would compare latency and errors before gradually increasing traffic. Each stage would have a documented rollback: restore the higher Ingress weight or DNS route and keep both implementations running.

Compatibility is the largest risk. ingress-nginx annotations do not map one-to-one to standard Gateway API fields. Custom authentication, snippets, regex routes, canary rules, protocol upgrades, buffering, and timeouts may need replacement or controller-specific extensions. Those features should be catalogued and explicitly accepted, replaced, or deferred.

After rollback confidence is demonstrated, I would reduce ingress-nginx traffic gradually, monitor an observation window, remove only superseded routes, and finally decommission ingress-nginx after certificates, DNS, monitoring, and alerting are verified.
