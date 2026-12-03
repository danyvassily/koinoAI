# Roadmap
## P0 — Spike bloquant
Inventaire des appareils et OS; Xcode et Rust targets aarch64-apple-ios et simulateur; preuve llama.cpp Metal sur appareil, HTTP et Tailscale entrants, tests lifecycle et entitlement. ADR sur FFI, dépendances, minimum OS, signature. Go/no-go sur accès distant; fallback LAN premier plan.
## P1 — Fondation
Projet Xcode SwiftUI, module Rust core, interface moteur, CI, stockage et clés, contrats API. Structure ios/, core/, docs/, tests/, scripts/. Pas de modèle embarqué.
## P2 — MVP
Catalogue HF, téléchargements reprenables, bibliothèque, import GGUF, moteur, chat streaming, API authentifiée, mode serveur, état thermique. Test end-to-end sur appareil physique.
## P3 — Connectivité et intégrations
Tailscale, tests distance et réseau changeant, client Mac avec health check, documentation Hermès/OpenCode, métriques MissionTokenLive, failover opt-in.
## P4 — Extensions
MLX, modèles multimodaux et tool calls selon compatibilité, expérimentation BGContinuedProcessingTask, distribution TestFlight. Pas de disponibilité arrière-plan garantie.
## Matrice de tests
Simulateur: UI/catalogue/erreurs. Appareil: Metal, mémoire, batterie, thermal, verrouillage, retour premier plan, LAN et Tailscale, téléchargement interrompu, fichier invalide, espace insuffisant. API: auth invalide, requête trop longue, modèle inconnu, SSE, déconnexion, surcharge. Vérifier absence de secrets et respect des licences.
## Priorité immédiate
Initialiser le noyau Rust et son contrat de serveur; aucune génération fictive. Puis intégrer Xcode et moteur réel. Les critères P0 ne sont pas encore validés.
