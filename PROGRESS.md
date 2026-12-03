# KoinoAI — Progression réelle

Dernière mise à jour : 2026-12-03
Branche : `main`
Dernier commit distant observé : `3c928f2` (`Secure Hugging Face GGUF downloads`), poussé sur `origin/main`.

## État actuel

- Documentation de cadrage lue intégralement : `AGENTS.md`, `README.md`, `docs/SPECIFICATIONS.md`, `docs/ROADMAP.md`.
- Cartographie initiale du dépôt effectuée dans `docs/codebase/`.
- Rust disponible : Cargo/rustc 1.94.1. Xcode disponible : 27.2 (build 27B52). Swift : 6.4.2.
- `cargo test` : 10 tests réussis après résolution des dépendances.
- `cargo fmt --check` : corrigé localement par `cargo fmt`.
- `cargo clippy --all-targets --all-features -- -D warnings` : 0 erreur.
- Smoke HTTP du binaire Rust : `/health` 200, `/v1/models` authentifié 200, chat stream valide 503 honnête `engine_unavailable`; serveur arrêté proprement.
- `xcodegen generate` : réussi avec XcodeGen 2.49.0; `ios/KoinoAI.xcodeproj` est maintenant versionné comme projet généré à partir de `ios/project.yml`.
- Build iOS `iphoneos` sans signature : réussi avec Xcode 27.2 / iOS SDK 27.2; SwiftUI, SwiftLlama et le lien llama.cpp/Metal compilent.
- Build des tests `iphonesimulator` : réussi (`build-for-testing`), incluant les tests XCTest arm64 et x86_64.
- Intégration Hugging Face : métadonnées de blobs demandées avec `blobs=true`; taille et SHA-256 LFS vérifiés avant publication quand le catalogue les fournit.
- Authentification Hugging Face : token de lecture facultatif dans le Keychain; l’en-tête `Authorization` est supprimé pour toute redirection hors domaine Hugging Face.
- Modèles gated : détectés et explicitement bloqués tant que le flux d’acceptation de licence n’existe pas.
- Tests du lot HF : fixtures XCTest pour métadonnées, taille et checksum; compilation du bundle de tests confirmée.
- Exécution XCTest simulateur : non exécutée; CoreSimulator renvoie `Connection refused` et aucun runtime/device disponible sur cet hôte.
- Inference réelle dans le serveur Rust : non connectée. Le chat Rust retourne encore 503 par conception.
- Inference locale SwiftLlama : le chemin compile et lie l’artefact llama.cpp/Metal vérifié; aucune génération sur appareil n’est encore validée.

## Étape en cours

**Lot 3 — téléchargement Hugging Face sécurisé et vérifié.** Validé par compilation `iphoneos`, `build-for-testing` simulateur et tests Rust; aucun poids volumineux n’est ajouté au dépôt et aucun téléchargement complet n’est déclaré comme testé. L’exécution XCTest et le transfert réel sur appareil restent à faire.

## À faire ensuite, dans l’ordre

1. Stabiliser le contrat moteur (`load`, `unload`, `generate`, `cancel`, `capabilities`) autour de l’inférence GGUF réelle.
2. Relier progressivement le serveur Rust au moteur Swift/Metal via une interface FFI explicite.
3. Ajouter reprise/récupération durable, acceptation de licence et validation complète des métadonnées GGUF.
4. Ajouter SSE/non-streaming réels, état serveur, lifecycle et tests d’intégration.
5. Traiter Tailscale, MLX et BGContinuedProcessingTask uniquement après preuve sur matériel compatible.

## Règles de preuve

- Aucun résultat iOS, Metal, Tailscale, MLX ou appareil physique n’est déclaré tant qu’une commande ou un test correspondant n’a pas réussi.
- Chaque lot validé doit être commité puis poussé sur `origin/main`.
- Aucun secret, poids de modèle, journal privé ou certificat ne doit entrer dans Git.
