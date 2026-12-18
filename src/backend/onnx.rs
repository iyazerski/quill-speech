use crate::audio::RATE;
use anyhow::{Context, Result, ensure};
use sherpa_onnx::{OfflineRecognizer, OfflineRecognizerConfig};
use std::path::Path;

pub struct Backend(OfflineRecognizer);

impl Backend {
    pub fn load(dir: &Path) -> Result<Self> {
        let path = |name: &str| Some(dir.join(name).to_string_lossy().into_owned());
        let mut config = OfflineRecognizerConfig::default();
        let model = &mut config.model_config;
        model.transducer.encoder = path("encoder.int8.onnx");
        model.transducer.decoder = path("decoder.int8.onnx");
        model.transducer.joiner = path("joiner.int8.onnx");
        model.tokens = path("tokens.txt");
        model.model_type = Some("nemo_transducer".into());
        model.provider = Some("cpu".into());
        model.num_threads = 4;
        model.modeling_unit = Some("bpe".into());
        model.bpe_vocab = path("bpe.vocab");
        config.decoding_method = Some("modified_beam_search".into());
        config.hotwords_score = 1.5;
        OfflineRecognizer::create(&config)
            .map(Self)
            .context("Cannot load Ribbon Clean")
    }

    pub fn transcribe(&mut self, samples: &[f32], terms: &[String]) -> Result<String> {
        ensure!(samples.len() >= RATE / 20, "Recording too short");
        // Sherpa reserves '/' for phrase boundaries and ':' for scores.
        let hotwords = terms
            .iter()
            .map(|term| term.replace(['/', ':', '\r', '\n', '\0'], " "))
            .filter(|s| !s.trim().is_empty())
            .collect::<Vec<_>>()
            .join("/");
        // Bound attention memory on long recordings. Split at a quiet 50 ms
        // frame near 30 s, not at a fixed boundary in the middle of a word.
        let mut rest = samples;
        let mut text = Vec::new();
        while rest.len() > 31 * RATE {
            let quietest = rest[25 * RATE..30 * RATE]
                .as_chunks::<{ RATE / 20 }>()
                .0
                .iter()
                .enumerate()
                .min_by_key(|(_, frame)| frame.iter().map(|x| x * x).sum::<f32>().to_bits())
                .unwrap()
                .0;
            let (part, tail) = rest.split_at(25 * RATE + quietest * (RATE / 20) + RATE / 40);
            text.push(self.decode(part, &hotwords)?);
            rest = tail;
        }
        text.push(self.decode(rest, &hotwords)?);
        Ok(text.join(" ").trim().to_owned())
    }

    fn decode(&self, samples: &[f32], hotwords: &str) -> Result<String> {
        let stream = if hotwords.is_empty() {
            self.0.create_stream()
        } else {
            self.0.create_stream_with_hotwords(hotwords)
        };
        stream.accept_waveform(RATE as i32, samples);
        self.0.decode(&stream);
        Ok(stream
            .get_result()
            .context("Ribbon failed to decode audio")?
            .text)
    }
}
