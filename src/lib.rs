mod catalog;

use std::sync::Arc;

uniffi::setup_scaffolding!();

#[derive(uniffi::Object)]
pub struct Catalog {
    apps: Vec<catalog::App>,
}

#[derive(uniffi::Record)]
pub struct Application {
    pub name: String,
    pub path: String,
}

#[uniffi::export]
impl Catalog {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            apps: catalog::installed(),
        })
    }

    pub fn search(&self, query: String) -> Vec<u64> {
        catalog::search(&self.apps, &query)
            .into_iter()
            .map(|index| index as u64)
            .collect()
    }

    pub fn application(&self, index: u64) -> Option<Application> {
        let app = self.apps.get(usize::try_from(index).ok()?)?;
        Some(Application {
            name: app.name.clone(),
            path: app.path.to_str()?.to_owned(),
        })
    }
}
