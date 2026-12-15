# ci-cd-m1

Projet de pipeline CI/CD avec **GitHub Actions**, appliqué à une petite application React TodoMVC.

L'application vient de [cypress-io/cypress-example-todomvc](https://github.com/cypress-io/cypress-example-todomvc) (licence MIT). Le projet porte sur la pipeline, pas sur l'application.

## Prérequis

- Node.js 22+
- Docker

## Lancer en local

```bash
npm install
npm run build
npm run serve
```

L'application est alors disponible à l'adresse affichée par `npm run serve` (le `baseUrl` de Cypress, `http://localhost:8888` par défaut).

## Lancer avec Docker

L'image est multi-stage : Node 22 construit l'application, puis nginx (alpine) sert uniquement les fichiers générés.

```bash
docker build -t todomvc .
docker run -d --name todomvc -p 8080:80 todomvc
```

- Application : <http://localhost:8080>
- Health check : <http://localhost:8080/healthz> (renvoie `ok`)

Arrêter et supprimer le conteneur :

```bash
docker rm -f todomvc
```

## Lint

```bash
npm run lint      # ESLint avec correction automatique (usage local)
npm run lint:ci   # ESLint sans correction, échoue en cas d'erreur (usage CI)
npm run types     # Vérification des types TypeScript
```

## Tests

Les tests end-to-end et d'accessibilité sont écrits avec Cypress (32 tests). Les contrôles d'accessibilité utilisent axe-core, injecté par `cypress-axe`.

Contre le serveur local (lancer d'abord `npm run serve` dans un autre terminal) :

```bash
npx cypress run
```

Contre l'image Docker (conteneur lancé comme ci-dessus) :

```bash
npx cypress run --config baseUrl=http://localhost:8080
```

Mode interactif :

```bash
npx cypress open
```

## Glossaire

| Terme | Définition |
|---|---|
| **CI** (intégration continue) | Chaque modification poussée sur la branche commune est automatiquement construite et testée, pour détecter les erreurs au plus tôt. |
| **CD** (livraison / déploiement continu) | Les étapes après la CI sont automatisées : empaquetage, publication et déploiement d'une version testée, sans intervention manuelle. |
| **GHCR** (GitHub Container Registry) | Le registre d'images Docker de GitHub, à l'adresse `ghcr.io`. Les images sont rattachées au dépôt et à ses permissions. |
| **Cypress** | Outil de tests end-to-end : il pilote un vrai navigateur et vérifie l'application comme le ferait un utilisateur. |