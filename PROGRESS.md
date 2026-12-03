# KoinoAI — Progression réelle

Dernière mise à jour : 2026-12-04
Branche : `main`
Dernier lot fonctionnel poussé : `8760cdd` (`Add MLX Swift inference path`). Les commits de progression associés sont poussés sur `origin/main`.

## État actuel

- Documentation de cadrage lue intégralement : `AGENTS.md`, `README.md`, `docs/SPECIFICATIONS.md`, `docs/ROADMAP.md`.
- Cartographie initiale du dépôt effectuée dans `docs/codebase/`.
- Rust disponible : Cargo/rustc 1.94.1. Xcode disponible : 27.2 (build 27B52). Swift : 6.4.2.
- `cargo test --all-features` : 20 tests réussis après ajout du serveur embarqué et du contrat FFI.
- `cargo fmt --check` : corrigé localement par `cargo fmt`.
- `cargo clippy --all-targets --all-features -- -D warnings` : 0 erreur.
- Smoke HTTP du binaire Rust : `/health` 200, `/v1/models` authentifié 200, chat stream valide 503 honnête `engine_unavailable`; serveur arrêté proprement.
- `xcodegen generate` : réussi avec XcodeGen 2.49.0; `ios/KoinoAI.xcodeproj` est maintenant versionné comme projet généré à partir de `ios/project.yml`.
- Build iOS `iphoneos` sans signature : réussi avec Xcode 27.2 / iOS SDK 27.2; SwiftUI, SwiftLlama et le lien llama.cpp/Metal compilent.
- Build des tests `iphonesimulator` : réussi (`build-for-testing`), incluant les tests XCTest arm64 et x86_64.
- Connectivité Swift↔Rust : `ServerClient` et `ServerView` appellent `/health`, `/v1/models` et le chat OpenAI/SSE; le token serveur est stocké dans le Keychain. Le binaire accepte `KOINO_BIND_ADDRESS`, avec loopback sécurisé par défaut.
- Intégration Hugging Face : métadonnées de blobs demandées avec `blobs=true`; taille et SHA-256 LFS vérifiés avant publication quand le catalogue les fournit.
- Validation GGUF : parse borné de l’en-tête version 2/3, compteurs, types de métadonnées et `general.architecture`; les fixtures XCTest ne se limitent plus au magic de quatre octets.
- Reprise HF foreground : `ModelStore` persiste les resume data `URLSession` sous un nom dérivé de l’identité du modèle et les réutilise après une relance; la session background et l’interruption réelle restent non testées.
- Authentification Hugging Face : token de lecture facultatif dans le Keychain; l’en-tête `Authorization` est supprimé pour toute redirection hors domaine Hugging Face.
- Modèles gated : détectés et explicitement bloqués tant que le flux d’acceptation de licence n’existe pas.
- Tailscale : aucune commande `tailscale`/`tailscaled` n’est installée sur l’hôte. La politique d’URL Swift refuse HTTP distant arbitraire et autorise uniquement loopback, HTTPS ou `*.ts.net`; aucune connexion tailnet réelle n’est déclarée.
- Tests du lot HF : fixtures XCTest pour métadonnées, taille et checksum; compilation du bundle de tests confirmée.
- Exécution XCTest simulateur : non exécutée; CoreSimulator renvoie `Connection refused` et aucun runtime/device disponible sur cet hôte.
- Inference réelle dans le serveur Rust : non connectée. La frontière `InferenceEngine` et la conversion `EngineRequest` existent, mais le binaire de production utilise encore `NoEngine` et retourne 503 par conception.
- Inference locale SwiftLlama : contrat `LocalInferenceEngine` ajouté autour du vrai `LlamaService` pour `load`, `unload`, `stream`, `cancel` et les capacités; le chemin compile et lie l’artefact llama.cpp/Metal vérifié, mais aucune génération sur appareil n’est encore validée.
- FFI Swift/Rust : header C stable, bibliothèque statique `koino-core` et build phase Xcode ajoutés; `InferenceRequest` passe par la validation Rust et le chemin local utilise le callback C pour appeler le vrai `LlamaService`, relayer les fragments et annuler. Le serveur Axum embarqué peut démarrer sur loopback, exposer health/models/SSE avec le même callback et s’arrêter proprement; le binaire desktop utilise encore `NoEngine`.
- Cycle de vie iOS : `InferenceCoordinator` possède le moteur local et le serveur embarqué au niveau de l’application; `LocalChatView` ne coupe plus le serveur lors de sa disparition, et le passage en arrière-plan déclenche arrêt serveur, annulation et déchargement. Le callback Swift réinitialise son état après annulation afin que les générations suivantes restent prêtes.
- Tailscale : `ServerClient` classe les endpoints loopback, MagicDNS `*.ts.net`, IPv4 tailnet `100.64.0.0/10`, IPv6 tailnet `fd7a:115c:a1e0::/48` et HTTPS; l’interface affiche le mode détecté et le client n’embarque aucune auth key. Les tests de politique et la compilation iOS sont validés, mais aucune connexion tailnet sur appareil n’est déclarée.
- MLX Swift : ajout d’un onglet safetensors séparé de GGUF, avec `MLXLLM`/`MLXLMCommon`, `LLMModelFactory`, `ChatSession`, téléchargement Hugging Face et tokenizer réels. Les adaptateurs `Downloader`/`TokenizerLoader` sont implémentés directement afin d’éviter le produit macro `MLXHuggingFace`, dont SwiftSyntax ne se résout pas dans le graphe simulateur. La compilation `iphoneos` et `iphonesimulator` est validée; l’exécution modèle sur Apple Silicon reste non prouvée.
- Validation de reprise MLX : `cargo test --all-features` réussit avec 20 tests, `cargo fmt --check` et Clippy réussissent. Le build XCTest MLX réussit; l’exécution ciblée reste bloquée par l’absence de runtime/device (`Unable to find a device matching ... iPhone 17`, CoreSimulator indisponible). Le commit `8760cdd` est poussé sur `origin/main`.
- Appareil physique détecté le 2026-12-04 : `devicectl` voit l’iPhone15,4 `00008120-00024C16025BC01E` comme jumelé, disponible et physique; le Mode développeur est maintenant activé. Le build signé est bloqué par l’absence d’identité de signature (`security find-identity`: 0 valide) et de profil de provisioning local; aucune installation ni génération réelle n’est déclarée.

## Étape en cours

**Lot 17 — validation sur iPhone en attente du provisioning Apple.** L’appareil et le Mode développeur sont prêts. Xcode réclame une équipe de développement, une identité de signature et un provisioning profile; après connexion d’un compte Apple dans Xcode et activation de la signature automatique, reprendre par build signé, installation, test XCTest ciblé puis génération SwiftLlama/MLX et cycle premier plan/arrière-plan.

## À faire ensuite, dans l’ordre

1. Connecter un compte Apple dans Xcode, sélectionner l’équipe de développement et activer la signature automatique, puis tester la génération SwiftLlama et MLX, l’annulation, la reprise des callbacks et le passage premier-plan/arrière-plan.
2. Vérifier la connexion réelle Mac↔iPhone via Tailscale, MagicDNS/IP tailnet, ACL et changement de réseau.
3. Ajouter reprise/récupération durable, acceptation de licence et index tensoriel GGUF complet.
4. Évaluer les API iOS de calcul en arrière-plan uniquement après preuve sur matériel compatible.

## Règles de preuve

- Aucun résultat iOS, Metal, Tailscale, MLX ou appareil physique n’est déclaré tant qu’une commande ou un test correspondant n’a pas réussi.
- Chaque lot validé doit être commité puis poussé sur `origin/main`.
- Aucun secret, poids de modèle, journal privé ou certificat ne doit entrer dans Git.
