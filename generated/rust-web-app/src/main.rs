use fohte_service_kit::sentry;
use tracing_subscriber::prelude::*;

fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Initialize Sentry before starting any async runtime: don't move this into `#[tokio::main]`.
    let _sentry_guard = sentry::init_from_env()?;

    let subscriber = tracing_subscriber::registry()
        .with(tracing_subscriber::filter::LevelFilter::INFO)
        .with(tracing_subscriber::fmt::layer().with_writer(std::io::stdout))
        .with(sentry::layer());
    tracing::subscriber::set_global_default(subscriber)?;

    if let Err(error) = run() {
        tracing::error!(error = %error, "application stopped with an error");
        return Err(error);
    }

    Ok(())
}

fn run() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    tracing::info!("Hello, world!");
    Ok(())
}

#[cfg(test)]
mod tests {
    use rstest::rstest;

    #[rstest]
    fn it_works() {
        assert_eq!(2 + 2, 4);
    }
}
