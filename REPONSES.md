Réponses aux huit questions
### Question 1 — Pourquoi PostgreSQL est-il un StatefulSet et Wiki.js un Deployment ?

PostgreSQL est une application avec état (stateful). Elle doit conserver ses données et disposer d'une identité stable.

Le StatefulSet permet d'associer un volume persistant à chaque Pod grâce à volumeClaimTemplates. Lorsqu'un Pod est remplacé, il peut retrouver son volume et ses données.

Wiki.js est déployé sous forme de Deployment, car ses données applicatives sont principalement stockées dans PostgreSQL. Ses Pods peuvent ainsi être remplacés et multipliés sans nécessiter une identité individuelle stable.

Cette architecture facilite la mise à jour et la montée en charge de Wiki.js, tout en assurant la persistance des données PostgreSQL.
