use std::path::PathBuf;

use cosmic::iced::futures::channel::mpsc::Sender;
use cosmic::iced::futures::{SinkExt, Stream, StreamExt, future};
use cosmic::iced::{Subscription, stream};
use image::{ImageBuffer, Rgba, RgbaImage};
use std::pin::Pin;

#[derive(Clone, Debug)]
/// Event emitted by the wallpaper subscription
pub enum WallpaperEvent {
    /// Started loading wallpapers
    Loading,
    /// Loaded wallpaper
    Load {
        path: PathBuf,
        display: ImageBuffer<Rgba<u8>, Vec<u8>>,
        selection: ImageBuffer<Rgba<u8>, Vec<u8>>,
    },
    /// Wallpaper source finished loading
    Loaded,
    /// An error ocurred loading wallpapers
    Error(String),
}

pub fn wallpapers(current_dir: PathBuf) -> cosmic::iced::Subscription<WallpaperEvent> {
    Subscription::run_with(current_dir, |current_dir: &PathBuf| {
        let current_dir = current_dir.clone();
        stream::channel(2, move |tx: Sender<WallpaperEvent>| async move {
            let current_dir = current_dir.clone();
            let images = cosmic_settings_wallpaper::load_each_from_path(current_dir).await;
            if let Err(err) = inner(tx, images).await {
                tracing::error!("Wallpapers subscription error: {:?}", err);
            }
            future::pending().await
        })
    })
}

/// Identifies the dynamic wallpaper subscription for a directory, apart from
/// the one loading the images in that directory.
#[derive(Hash)]
struct DynamicDir(PathBuf);

/// Loads the dynamic (HEIF/HEIC) wallpapers in a directory.
pub fn dynamic_wallpapers(dir: PathBuf) -> cosmic::iced::Subscription<WallpaperEvent> {
    Subscription::run_with(DynamicDir(dir), |DynamicDir(dir): &DynamicDir| {
        let dir = dir.clone();
        stream::channel(2, move |tx: Sender<WallpaperEvent>| async move {
            let images = cosmic_settings_wallpaper::load_each_dynamic_from_path(dir.clone()).await;
            if let Err(err) = inner(tx, images).await {
                tracing::error!("Dynamic wallpapers subscription error: {:?}", err);
            }
            future::pending().await
        })
    })
}

async fn inner(
    tx: Sender<WallpaperEvent>,
    mut stream: Pin<Box<dyn Send + Stream<Item = (PathBuf, RgbaImage, RgbaImage)>>>,
) -> anyhow::Result<()> {
    tx.clone().send(WallpaperEvent::Loading).await?;

    while let Some((path, display, selection)) = stream.next().await {
        if let Err(e) = tx
            .clone()
            .send(WallpaperEvent::Load {
                path,
                display,
                selection,
            })
            .await
        {
            tracing::error!("Failed to send WallpaperEvent: {:?}", e);
        }
    }

    tx.clone().send(WallpaperEvent::Loaded).await?;

    Ok(())
}
