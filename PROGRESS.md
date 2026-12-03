# KoinoAI — Progression réelle

Dernière mise à jour : 2026-12-03
Branche : `main`
Dernier commit distant observé : `b6a87d2` (`Record pushed Rust foundation progress`), poussé sur `origin/main`.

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
- Exécution XCTest simulateur : non exécutée; CoreSimulator renvoie `Connection refused` et aucun runtime/device disponible sur cet hôte.
- Inference réelle dans le serveur Rust : non connectée. Le chat Rust retourne encore 503 par conception.
- Inference locale SwiftLlama : le chemin compile et lie l’artefact llama.cpp/Metal vérifié; aucune génération sur appareil n’est encore validée.

## Étape en cours

**Lot 2 — fondation Xcode/llama.cpp/Metal.** Validé par compilation `iphoneos` et `build-for-testing` simulateur; l’exécution simulateur et appareil restent à faire.

## À faire ensuite, dans l’ordre

1. Stabiliser le contrat moteur (`load`, `unload`, `generate`, `cancel`, `capabilities`) autour de l’inference GGUF réelle.
2. Relier progressivement le serveur Rust au moteur Swift/Metal via une interface FFI explicite.
3. Finaliser téléchargement HF, authentification Keychain, reprise et intégrité des fichiers.
4. Ajouter SSE/non-streaming réels, état serveur, lifecycle et tests d’intégration.
5. Traiter Tailscale, MLX et BGContinuedProcessingTask uniquement après preuve sur matériel compatible.

## Règles de preuve

- Aucun résultat iOS, Metal, Tailscale, MLX ou appareil physique n’est déclaré tant qu’une commande ou un test correspondant n’a pas réussi.
- Chaque lot validé doit être commité puis poussé sur `origin/main`.
- Aucun secret, poids de modèle, journal privé ou certificat ne doit entrer dans Git.
