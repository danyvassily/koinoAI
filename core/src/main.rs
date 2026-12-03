#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let token = std::env::var("KOINO_API_KEY")?;
    let app = koino_core::router(token).map_err(std::io::Error::other)?;
    // Desktop smoke-test only; mobile lifecycle and network exposure are pending.
    let listener = tokio::net::TcpListener::bind("127.0.0.1:8080").await?;
    axum::serve(listener, app).await?;
    Ok(())
}
