# KoinoAI — Spécifications v0.1
## Vision
Transformer iPhone/iPad en nœuds d'inférence privés, accessibles depuis macOS, Hermès et OpenCode via API compatible OpenAI. Catalogue Hugging Face universel en recherche, exécution limitée aux architectures réellement supportées. Pas de cloud obligatoire, pas de télémétrie par défaut.
## Architecture
SwiftUI natif iOS/iPadOS 26+ (choix initial à valider), Swift concurrency pour cycle de vie, URLSession pour téléchargement, Rust pour cœur HTTP Axum et logique portable, UniFFI ou pont C explicite pour FFI. llama.cpp/Metal pour GGUF en premier; MLX Swift LM en deuxième moteur, Core ML/ONNX et multimodal ultérieurement. Aucun chargement de code Python distant ni trust_remote_code. SQLite ou SwiftData pour métadonnées; Keychain pour secrets. Moteur isolé derrière interface load, unload, generate, cancel, capabilities; annulation et backpressure jusqu'au moteur. Un seul modèle chargé et une génération simultanée par défaut.
## Catalogue
Recherche paginée via https://huggingface.co/api/models, filtres architecture, taille, licence, quantification, tâche. Fiche avec model card, fichiers, révision SHA, poids total, compatibilité estimée et statut vérifié. Authentification HF facultative via token lecture dans Keychain, modèles gated seulement après acceptation de licence. URLSession background downloads lorsque possible, reprise, stockage Application Support exclu des sauvegardes, fichiers temporaires et renommage atomique, validation taille/hash lorsque disponible, protection traversal et quotas. Ne pas transmettre token aux domaines non approuvés; vérifier redirections. Import GGUF local via Files. Suppression interdite pendant utilisation.
## Interface
Onglets Explorer, Bibliothèque, Chat, Serveur, Réglages. iPad split view, iPhone navigation adaptative. FR/EN, VoiceOver, Dynamic Type, thèmes clair/sombre. Dashboard réel: modèle, état serveur, IP/port, clients, file, tokens/s mesurés, TTFT, mémoire et état thermique (pas de température fictive). Mode serveur écran sombre et idle timer désactivé seulement pendant activation; restauration à arrêt.
## API
GET /health (minimal sans secret), GET /v1/models, POST /v1/chat/completions, streaming SSE avec data JSON et [DONE], réponses non streaming et erreurs OpenAI structurées. Bearer token aléatoire rotatif obligatoire hors health; comparaison temps constant; limites taille requête/contexte, concurrence, timeout, annulation lors déconnexion. Réponses 400/401/404/429/503 selon cas. Tool calls, embeddings, vision uniquement si implémentés et testés; refuser explicitement sinon. Ne pas simuler usage ou capacités. Contrat interne /node/status authentifié: version, lifecycle, model, queue, thermal, mémoire, capabilities.
## Réseau
Loopback par défaut; activation LAN/Tailscale explicite, permission réseau local, Bonjour facultatif; aucune redirection de port publique. Tailscale installé séparément sur chaque appareil, VPN On Demand et ACL limitant accès Mac -> nœuds. Vérifier réception réelle via IP tailnet/MagicDNS sur matériel; ne pas supposer qu'une interface VPN est accessible au listener. HTTP seulement via canal privé chiffré Tailscale ou test local explicitement autorisé; TLS pour autres réseaux. Clé distincte par nœud. Pas d'auth key Tailscale embarquée. QR de configuration sans secret par défaut. Mac: proxy/routage par santé/capacités, circuit breaker et repli explicite vers local/cloud autorisé; pas de retry aveugle après émission de tokens. MissionTokenLive: métriques agrégées opt-in sans prompts.
## Cycle de vie iOS
Tailscale ne maintient pas l'application active. Mode premier plan dédié = cible MVP. Expérimenter BGContinuedProcessingTask pour traitement initié par utilisateur; vérifier entitlement GPU et support matériel, expiration, progression et annulation. Aucun contournement audio/VPN/push artificiel. Un nœud suspendu devient indisponible; Mac détecte timeout et bascule. Ne jamais promettre réception permanente écran verrouillé. Tester écran actif, changement app, verrouillage, retour premier plan, 1/5/15/30/60 min, réseau Wi-Fi/5G, redémarrage, pression mémoire, chauffe, batterie et chargeur. Résultats documentés par appareil/OS.
## Ressources
Estimer poids + KV cache + buffers; taille fichier != RAM. Démarrer 1–3B Q4, contexte prudent 2048, ajustable, refus en mémoire insuffisante. Réagir aux alertes mémoire et thermalState serious/critical, arrêter proprement si nécessaire. Mesurer sur appareils physiques; pas de seuil universel. Aucun partage automatique RAM entre appareils.
## Sécurité et confidentialité
Pas de secrets ou poids dans Git. Logs expurgés, prompts non conservés par défaut, effacement local. Limites HTTP, validation JSON et chemins, audit dépendances et licences. Révisions des modèles épinglées, aucun exécutable téléchargé. Examiner App Store Review Guidelines et distribution Xcode/TestFlight; signature Apple nécessaire, Google OAuth ne la remplace pas.
## Validation
Tests Rust unitaires/intégration API (auth, SSE, erreur, concurrence, annulation); Swift unitaires (catalogue, téléchargement, stockage, lifecycle), UI tests; CI macOS build simulateur sans signature et Rust fmt/clippy/test; device smoke test Metal, Tailscale, mémoire. Tests curl depuis Mac et intégration Hermès avec base_url /v1, modèle réel et token Keychain. Critère MVP: télécharger un GGUF compatible, générer localement, servir une requête stream depuis Mac via LAN et Tailscale, arrêt propre et état indisponible détecté. Aucun résultat de test inventé.
## Références à vérifier avant implémentation
- https://huggingface.co/docs/hub/api
- https://github.com/ggml-org/llama.cpp
- https://github.com/ml-explore/mlx-swift-lm
- https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask
- https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.background-tasks.continued-processing.gpu
- https://tailscale.com/kb/
- https://developer.apple.com/app-store/review/guidelines/
- https://platform.openai.com/docs/api-reference/chat
Versions exactes et compatibilités à vérifier et verrouiller lors du spike; modèle exact iPad/iPhone encore inconnu.
