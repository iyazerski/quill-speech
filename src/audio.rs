use anyhow::{Context, Result, anyhow, ensure};
use std::io::Cursor;
use symphonia::core::{
    codecs::audio::well_known::CODEC_ID_AAC,
    formats::TrackType,
    io::{MediaSource, MediaSourceStream},
};

pub const RATE: usize = 16_000;
const MAX_SECONDS: usize = 300;

pub fn recording(data: Vec<u8>, rate: Option<usize>) -> Result<Vec<f32>> {
    if let Some(rate) = rate {
        ensure!(
            (8000..=192000).contains(&rate)
                && data.len().is_multiple_of(2)
                && data.len() / 2 <= MAX_SECONDS * rate,
            "Expected at most five minutes of mono signed 16-bit PCM"
        );
        let samples = data
            .as_chunks::<2>()
            .0
            .iter()
            .map(|&b| i16::from_le_bytes(b) as f32 / 32768.)
            .collect();
        return resample(samples, rate);
    }
    ensure!(
        data.get(4..8) == Some(b"ftyp"),
        "Expected an MPEG-4 recording"
    );
    decode(Box::new(Cursor::new(data)), true)
}

// Both normal and fragmented MP4 are read from the supplied bytes. A pipe
// request never supplies a file name or a URL to the decoder.
pub fn decode(source: Box<dyn MediaSource>, worker: bool) -> Result<Vec<f32>> {
    let stream = MediaSourceStream::new(source, Default::default());
    let mut format = symphonia::default::get_probe().probe(
        &Default::default(),
        stream,
        Default::default(),
        Default::default(),
    )?;
    let track = format
        .default_track(TrackType::Audio)
        .context("No audio track")?;
    let id = track.id;
    let params = track
        .codec_params
        .as_ref()
        .and_then(|p| p.audio())
        .context("No audio parameters")?;
    ensure!(!worker || params.codec == CODEC_ID_AAC, "Expected AAC");
    let mut decoder =
        symphonia::default::get_codecs().make_audio_decoder(params, &Default::default())?;
    let mut samples = Vec::new();
    let mut frame = Vec::<f32>::new();
    let mut rate = 0;
    while let Some(packet) = format.next_packet()? {
        if packet.track_id != id {
            continue;
        }
        let buf = decoder.decode(&packet)?;
        let spec = buf.spec();
        ensure!(
            rate == 0 || rate == spec.rate() as usize,
            "Sample rate changed"
        );
        rate = spec.rate() as usize;
        let channels = spec.channels().count();
        ensure!(
            (8000..=192000).contains(&rate) && channels > 0,
            "Unsupported audio format"
        );
        ensure!(
            !worker || samples.len() + buf.frames() <= MAX_SECONDS * rate,
            "Recording exceeds five minutes"
        );
        frame.resize(buf.samples_interleaved(), 0.);
        buf.copy_to_slice_interleaved(&mut frame);
        samples.extend(
            frame
                .chunks_exact(channels)
                .map(|s| s.iter().sum::<f32>() / channels as f32),
        );
    }
    ensure!(!samples.is_empty(), "No recorded audio");
    resample(samples, rate)
}

fn resample(mut samples: Vec<f32>, rate: usize) -> Result<Vec<f32>> {
    if rate == RATE {
        return Ok(samples);
    }
    let mut resampler = speexdsp_resampler::State::new(1, rate, RATE, 5)
        .map_err(|e| anyhow!("Invalid sample rate: {e:?}"))?;
    resampler.skip_zeros();
    let mut output = vec![0.; (samples.len() * RATE).div_ceil(rate)];
    samples.resize(samples.len() + resampler.get_input_latency(), 0.);
    let (_, written) = resampler
        .process_float(0, &samples, &mut output)
        .map_err(|e| anyhow!("Resampling failed: {e:?}"))?;
    output.truncate(written);
    Ok(output)
}
