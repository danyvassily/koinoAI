#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let token = std::env::var("KOINO_API_KEY")?;
    let app = koino_core::router(token).map_err(std::io::Error::other)?;
    let bind_address =
        std::env::var("KOINO_BIND_ADDRESS").unwrap_or_else(|_| "127.0.0.1:8080".to_owned());
    // Keep loopback as the safe default; LAN/Tailscale exposure must be explicit.
    let listener = tokio::net::TcpListener::bind(bind_address).await?;
    axum::serve(listener, app).await?;
    Ok(())
}
