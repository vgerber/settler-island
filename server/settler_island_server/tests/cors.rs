//! A browser page on another origin (the web client) may call the session routes only when its origin is allowed.

mod common;

use axum::http::HeaderValue;
use common::{start, test_config};
use settler_island_server::Config;

const PAGE_ORIGIN: &str = "http://127.0.0.1:8260";

async fn preflight(config: Config, origin: &str) -> reqwest::Response {
    let address = start(config).await;
    reqwest::Client::new()
        .request(
            reqwest::Method::OPTIONS,
            format!("http://{address}/api/v1/sessions/guest"),
        )
        .header("Origin", origin)
        .header("Access-Control-Request-Method", "POST")
        .header("Access-Control-Request-Headers", "content-type")
        .send()
        .await
        .unwrap()
}

#[tokio::test]
async fn an_allowed_page_origin_passes_the_preflight() {
    let config = Config {
        allowed_origins: vec![HeaderValue::from_static(PAGE_ORIGIN)],
        ..test_config()
    };
    let response = preflight(config, PAGE_ORIGIN).await;
    assert!(response.status().is_success());
    assert_eq!(
        response.headers()["access-control-allow-origin"],
        PAGE_ORIGIN
    );
}

#[tokio::test]
async fn other_origins_get_no_cors_headers() {
    let config = Config {
        allowed_origins: vec![HeaderValue::from_static(PAGE_ORIGIN)],
        ..test_config()
    };
    let response = preflight(config, "http://evil.example").await;
    assert!(!response
        .headers()
        .contains_key("access-control-allow-origin"));
    let response = preflight(test_config(), PAGE_ORIGIN).await;
    assert!(!response
        .headers()
        .contains_key("access-control-allow-origin"));
}

#[tokio::test]
async fn an_allowed_page_origin_may_read_the_server_config() {
    let config = Config {
        allowed_origins: vec![HeaderValue::from_static(PAGE_ORIGIN)],
        ..test_config()
    };
    let address = start(config).await;
    let response = reqwest::Client::new()
        .get(format!("http://{address}/api/v1/config"))
        .header("Origin", PAGE_ORIGIN)
        .send()
        .await
        .unwrap();

    assert!(response.status().is_success());
    assert_eq!(
        response.headers()["access-control-allow-origin"],
        PAGE_ORIGIN
    );
}
