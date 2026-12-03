# KoinoAI — Progression réelle

Dernière mise à jour : 2026-12-03
Branche : `main`
Dernier commit distant observé : `8a0a72e` (`Harden Rust API bootstrap and document baseline`), poussé sur `origin/main`.

## État actuel

- Documentation de cadrage lue intégralement : `AGENTS.md`, `README.md`, `docs/SPECIFICATIONS.md`, `docs/ROADMAP.md`.
- Cartographie initiale du dépôt effectuée dans `docs/codebase/`.
- Rust disponible : Cargo/rustc 1.94.1. Xcode disponible : 27.2 (build 27B52). Swift : 6.4.2.
- `cargo test` : 10 tests réussis après résolution des dépendances.
- `cargo fmt --check` : corrigé localement par `cargo fmt`.
- `cargo clippy --all-targets --all-features -- -D warnings` : 0 erreur.
- Smoke HTTP du binaire Rust : `/health` 200, `/v1/models` authentifié 200, chat stream valide 503 honnête `engine_unavailable`; serveur arrêté proprement.
- Build iOS : non exécuté. `ios/project.yml` existe, mais `xcodegen` n’est pas installé et aucun `.xcodeproj` n’est présent.
- Inference réelle dans le serveur Rust : non connectée. Le chat Rust retourne encore 503 par conception.
- Inference locale SwiftLlama : présente dans le code source, non validée par compilation ou appareil.

## Étape en cours

**Lot 1 — audit et fondation API Rust.** Validé localement : corriger les erreurs Clippy, renforcer le contrat HTTP testable et documenter les résultats sans prétendre avoir validé iOS ou un appareil.

## À faire ensuite, dans l’ordre

1. Valider/générer le projet Xcode et obtenir un build simulateur ou documenter précisément un blocage.
2. Stabiliser le contrat moteur (`load`, `unload`, `generate`, `cancel`, `capabilities`) autour de l’inference GGUF réelle.
3. Relier progressivement le serveur Rust au moteur Swift/Metal via une interface FFI explicite.
4. Finaliser téléchargement HF, authentification Keychain, reprise et intégrité des fichiers.
5. Ajouter SSE/non-streaming réels, état serveur, lifecycle et tests d’intégration.
6. Traiter Tailscale, MLX et BGContinuedProcessingTask uniquement après preuve sur matériel compatible.

## Règles de preuve

- Aucun résultat iOS, Metal, Tailscale, MLX ou appareil physique n’est déclaré tant qu’une commande ou un test correspondant n’a pas réussi.
- Chaque lot validé doit être commité puis poussé sur `origin/main`.
- Aucun secret, poids de modèle, journal privé ou certificat ne doit entrer dans Git.
