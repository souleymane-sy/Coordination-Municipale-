# COORDINATION & GESTION MUNICIPALE (Commune de Thiaroye sur Mer)

Conçue et créée par **Souleymane SY, Consultant spécialiste en gestion de projets** (F’ASTACO Consulting). © 2026 Souleymane SY. Tous droits réservés (voir LICENSE).

Application web installable (Android, iPhone, Windows) de coordination, de gestion administrative et de pilotage municipal.

- Les données sont dans une base Supabase (offre gratuite) avec des règles d'accès par niveau, vérifiées par le serveur.
- L'application elle-même est hébergée gratuitement par GitHub Pages.
- Ce dépôt est public : il ne contient aucune donnée de la Commune, aucun nom ni téléphone d'agent, aucun script SQL et aucun mot de passe. N'y déposez jamais une sauvegarde. La clé inscrite dans `js/cm-db.js` est une clé publique, prévue pour être visible.

## Contenu

| Fichier | Rôle |
|---|---|
| `index.html` | L'application (écrans, règles d'affichage, tableaux de bord) |
| `js/cm-db.js` | Connexion à la base Supabase, aux fichiers et aux comptes |
| `js/supabase.js`, `js/purify.min.js` | Bibliothèques fournies avec l'application (Supabase 2.119.1, DOMPurify 3.1.6) |
| `sw.js`, `manifest.webmanifest`, `icons/` | Installation sur téléphone et ordinateur |

## Mise en service (une seule fois)

1. Dans Supabase, ouvrez SQL Editor puis New query. Collez le script d'installation (conservé hors de ce dépôt, avec les correctifs), remplacez `VOTRE_IDENTIFIANT` et `VOTRE_MOT_DE_PASSE` tout en bas, puis cliquez sur Run.
   - Désactivez d'abord la traduction automatique du navigateur (Chrome propose parfois de traduire la page) : un code traduit ne fonctionne plus.
   - L'identifiant s'écrit en minuscules sans accent ni tiret, avec des points si besoin : `prenom.nom` et non `Prenom-nom`.
2. Dans Supabase, ouvrez Authentication, puis Sign In / Providers, et désactivez « Allow new users to sign up ». Seul le Secrétaire permanent crée les comptes, depuis l'application.
3. Ouvrez l'application, connectez-vous, puis allez dans Paramètres, « Importer les données de l'ancienne plateforme ».
4. Dans Cahiers de bord, cliquez sur « Installer les cahiers de bord ». Dans Finances, cliquez sur « Charger les comptes ».
5. Dans Comptes et mots de passe, créez le compte de chaque agent et remettez-lui son identifiant et son mot de passe.

## En cas de problème

- **Une page ne s'affiche plus après une modification** : sur GitHub, ouvrez le dépôt, puis l'onglet « Commits ». Ouvrez la dernière version qui fonctionnait et utilisez « Revert ». L'ancienne version est en ligne en une ou deux minutes.
- **Un agent ne peut plus se connecter** : dans Comptes et mots de passe, vérifiez que son compte est actif et donnez-lui un nouveau mot de passe.
- **Un agent ne voit pas ce qu'il devrait voir** : ses droits suivent sa fiche dans Personnel (rôle, division, bureau). Vérifiez aussi que son compte est relié à la bonne fiche.
- **La base est en pause** (après 7 jours sans aucune connexion, sur l'offre gratuite) : ouvrez le projet dans Supabase et cliquez sur « Restore project ».
- **Sauvegarde** : dans l'application, Paramètres, « Télécharger la sauvegarde complète, fichiers compris (.zip) », puis « Contrôler une sauvegarde ».

Pour signaler un bug, notez la page concernée, ce que vous avez fait, et faites une capture d'écran. Transmettez le tout dans le projet Claude.

## Mise à jour de l'application

Après chaque modification de `index.html` ou d'un fichier de `js/`, changez la valeur `VERSION` en haut de `sw.js`. Les appareils prennent alors la nouvelle version à leur prochaine ouverture.
