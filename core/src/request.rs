use serde::Deserialize;

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ChatRequest {
    pub model: String,
    pub messages: Vec<Message>,
    #[serde(default)]
    pub stream: bool,
    pub temperature: Option<f32>,
    pub max_tokens: Option<u32>,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Message {
    pub role: Role,
    pub content: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Role {
    System,
    User,
    Assistant,
}

impl Role {
    fn is_supported(&self) -> bool {
        matches!(self, Self::System | Self::User | Self::Assistant)
    }
}

impl ChatRequest {
    pub fn validate(&self) -> Result<(), &'static str> {
        if self.model.trim().is_empty() || self.model.len() > 512 {
            return Err("Invalid model identifier");
        }
        if self.messages.is_empty() || self.messages.len() > 64 {
            return Err("Expected between 1 and 64 messages");
        }
        let mut bytes = 0usize;
        for message in &self.messages {
            if !message.role.is_supported() {
                return Err("Unsupported message role");
            }
            bytes = bytes.saturating_add(message.content.len());
        }
        if bytes > 64 * 1024 {
            return Err("Messages exceed byte limit");
        }
        if let Some(t) = self.temperature {
            if !t.is_finite() || !(0.0..=2.0).contains(&t) {
                return Err("Invalid temperature");
            }
        }
        if let Some(n) = self.max_tokens {
            if !(1..=2048).contains(&n) {
                return Err("Invalid max_tokens");
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn valid_request() {
        let r: ChatRequest = serde_json::from_str(
            r#"{"model":"local","messages":[{"role":"user","content":"hello"}],"stream":true}"#,
        )
        .unwrap();
        assert!(r.validate().is_ok());
    }
    #[test]
    fn unsupported_tools_rejected() {
        assert!(serde_json::from_str::<ChatRequest>(
            r#"{"model":"local","messages":[],"tools":[]}"#
        )
        .is_err());
    }
    #[test]
    fn invalid_limit_rejected() {
        let r: ChatRequest = serde_json::from_str(
            r#"{"model":"local","messages":[{"role":"user","content":"hello"}],"max_tokens":9000}"#,
        )
        .unwrap();
        assert!(r.validate().is_err());
    }
}
