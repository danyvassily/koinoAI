# KoinoAI — Progression réelle

Dernière mise à jour : 2026-12-03
Branche : `main`
Dernier commit distant observé : `c88f5a2` (`Connect Swift server status client`), poussé sur `origin/main`.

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
- Connectivité Swift↔Rust : `ServerClient` et `ServerView` appellent réellement `/health` et `/v1/models`; le token serveur est stocké dans le Keychain. Le binaire accepte `KOINO_BIND_ADDRESS`, avec loopback sécurisé par défaut.
- Intégration Hugging Face : métadonnées de blobs demandées avec `blobs=true`; taille et SHA-256 LFS vérifiés avant publication quand le catalogue les fournit.
- Authentification Hugging Face : token de lecture facultatif dans le Keychain; l’en-tête `Authorization` est supprimé pour toute redirection hors domaine Hugging Face.
- Modèles gated : détectés et explicitement bloqués tant que le flux d’acceptation de licence n’existe pas.
- Tests du lot HF : fixtures XCTest pour métadonnées, taille et checksum; compilation du bundle de tests confirmée.
- Exécution XCTest simulateur : non exécutée; CoreSimulator renvoie `Connection refused` et aucun runtime/device disponible sur cet hôte.
- Inference réelle dans le serveur Rust : non connectée. La frontière `InferenceEngine` et la conversion `EngineRequest` existent, mais le binaire de production utilise encore `NoEngine` et retourne 503 par conception.
- Inference locale SwiftLlama : contrat `LocalInferenceEngine` ajouté autour du vrai `LlamaService` pour `load`, `unload`, `stream`, `cancel` et les capacités; le chemin compile et lie l’artefact llama.cpp/Metal vérifié, mais aucune génération sur appareil n’est encore validée.

## Étape en cours

**Lot 7 — connectivité Swift vers le serveur Rust.** Validé par 13 tests Rust, `cargo fmt --check`, Clippy, build release, smoke HTTP réel, build iPhone et `build-for-testing` simulateur. Swift vérifie maintenant réellement la santé et les modèles exposés, sans prétendre que le chat distant est connecté; l’exécution XCTest et l’accès réseau depuis un appareil restent à faire.

## À faire ensuite, dans l’ordre

1. Ajouter le client Swift des chat completions et la consommation SSE/non-streaming avec tests d’intégration.
2. Relier progressivement le serveur Rust au moteur Swift/Metal via une interface FFI explicite.
3. Ajouter Tailscale, lifecycle serveur et tests réseau sur appareil.
4. Ajouter reprise/récupération durable, acceptation de licence et validation complète des métadonnées GGUF.
5. Traiter Tailscale, MLX et BGContinuedProcessingTask uniquement après preuve sur matériel compatible.

## Règles de preuve

- Aucun résultat iOS, Metal, Tailscale, MLX ou appareil physique n’est déclaré tant qu’une commande ou un test correspondant n’a pas réussi.
- Chaque lot validé doit être commité puis poussé sur `origin/main`.
- Aucun secret, poids de modèle, journal privé ou certificat ne doit entrer dans Git.
