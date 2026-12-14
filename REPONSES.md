Réponses aux huit questions
### Question 1 — Pourquoi PostgreSQL est-il un StatefulSet et Wiki.js un Deployment ?

PostgreSQL est une application avec état (stateful). Elle doit conserver ses données et disposer d'une identité stable.

Le StatefulSet permet d'associer un volume persistant à chaque Pod grâce à volumeClaimTemplates. Lorsqu'un Pod est remplacé, il peut retrouver son volume et ses données.

Wiki.js est déployé sous forme de Deployment, car ses données applicatives sont principalement stockées dans PostgreSQL. Ses Pods peuvent ainsi être remplacés et multipliés sans nécessiter une identité individuelle stable.

Cette architecture facilite la mise à jour et la montée en charge de Wiki.js, tout en assurant la persistance des données PostgreSQL.

### Question 2 — À quoi servent les vagues de synchronisation ici ? Que se passerait-il sans elles ?

Les vagues de synchronisation permettent de contrôler
l'ordre de déploiement des ressources par Argo CD.

Dans notre plateforme :

- La vague 0 déploie PostgreSQL et les ressources
  nécessaires à l'initialisation du stockage de sauvegarde.
- La vague 1 déploie Wiki.js, son Service, son Ingress
  et le CronJob de sauvegarde.
- La phase PostSync exécute un Job qui vérifie
  la disponibilité de Wiki.js sur /healthz.

Argo CD attend que les ressources d'une vague soient
synchronisées et saines avant de passer à la suivante.

Sans ces vagues, Wiki.js pourrait être déployé avant
que PostgreSQL soit disponible. Cela pourrait entraîner
des attentes supplémentaires ou des erreurs de connexion.

L'InitContainer constitue une protection complémentaire
en attendant que PostgreSQL accepte les connexions.

Les vagues rendent ainsi le déploiement plus prévisible
et facilitent le diagnostic des problèmes.

### Question 3 — Pourquoi la production est-elle en synchronisation manuelle ? Donner un argument pour activer selfHeal en production et un contre.

La synchronisation manuelle permet de contrôler les modifications avant leur application en production. L'opérateur peut examiner les différences entre Git et le cluster, vérifier les changements et choisir le moment du déploiement.

L'activation de selfHeal présente l'avantage de corriger automatiquement les modifications manuelles non conformes à l'état déclaré dans Git.

Cependant, elle peut également annuler une intervention d'urgence effectuée par un administrateur pendant un incident.

Dans ce projet, la synchronisation manuelle de la production privilégie le contrôle des changements, tandis que le staging utilise une synchronisation automatique avec prune et selfHeal.

### Question 6 — Pourquoi helm list -n wiki-prod ne montre-t-il rien alors que tout est déployé avec un chart Helm ?

Argo CD utilise Helm comme moteur de génération des manifestes Kubernetes.

Il effectue le rendu des templates Helm, puis applique et supervise les ressources Kubernetes lui-même.

Contrairement à une installation classique avec helm install, Argo CD ne crée pas de release Helm enregistrée dans le cluster.

Par conséquent, les ressources sont présentes dans Kubernetes et suivies par Argo CD, mais elles ne sont pas répertoriées par la commande helm list.

### Question 7 — Que protège exactement l'AppProject ? Montrer cette protection en essayant de déployer dans default avec le projet wiki.

L'AppProject définit le périmètre dans lequel les applications Argo CD d'un projet sont autorisées à fonctionner.

Dans notre configuration, le projet wiki impose les restrictions suivantes :

- Un seul dépôt Git source autorisé.
- Deux namespaces de destination autorisés : wiki-staging et wiki-prod.
- Uniquement le cluster Kubernetes local.
- Interdiction des ressources de niveau cluster.
- Interdiction de gérer les ResourceQuota et LimitRange.

La détection des ressources orphelines est également activée afin de signaler les ressources non suivies par les applications Argo CD. Il s'agit d'un mécanisme d'avertissement et non d'une interdiction.

Pour vérifier les restrictions de destination, j'ai exécuté :

```bash
argocd app create wiki-test-interdit \
  --project wiki \
  --repo https://github.com/sheOpsLabs/Tp-weekend-g35.git \
  --revision main \
  --path charts/wiki-platform \
  --dest-server https://kubernetes.default.svc \
  --dest-namespace default \
  --values values-staging.yaml
```

Résultat : Argo CD a refusé la création de l'application avec une erreur InvalidSpecError, car le namespace default ne figure pas parmi les destinations autorisées.

La commande argocd app list a confirmé que l'application de test n'avait pas été créée et que les deux applications existantes étaient toujours Synced et Healthy.

Ce test démontre que l'AppProject empêche les applications du projet wiki de cibler des namespaces non autorisés. Cette protection complète les mécanismes de sécurité Kubernetes, mais ne remplace pas le RBAC Kubernetes pour les utilisateurs ayant un accès direct au cluster.

## Lot 5 — Scénarios d'exploitation

### S1 — Évolution et promotion staging vers prod



### S2 — Mauvaise version poussée en staging



### S3 — Modification manuelle en prod (drift)



### S4 — Sauvegarde et restauration



### S5 — Désastre en staging

