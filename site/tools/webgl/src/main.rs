//! Turns the site's shader into GLSL for browsers that have WebGL and no WebGPU: `webgl SHADER.wgsl TO/`.
//! It is run by tools/webgl.sh, and only when the shader has changed.
use naga::{back::glsl, front::wgsl, proc::BoundsCheckPolicies, valid, ShaderStage};
use std::{env, fs};

fn main() {
    let args: Vec<String> = env::args().collect();
    // What is the pipeline's to set in WebGPU is a constant here, which the page writes anew for each set of lights.
    let words: String = fs::read_to_string(&args[1]).unwrap().lines().map(|line| match line.split_once(" override ") {
        Some((_, rest)) => format!("const {rest}\n"),
        None => format!("{line}\n"),
    }).collect();
    let module = wgsl::parse_str(&words).unwrap_or_else(|e| panic!("{}", e.emit_to_string(&words)));
    let info = valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::all()).validate(&module).unwrap();
    let options = glsl::Options { version: glsl::Version::Embedded { version: 300, is_webgl: true }, writer_flags: glsl::WriterFlags::empty(), ..Default::default() };
    for (stage, entry) in [(ShaderStage::Vertex, "corner"), (ShaderStage::Vertex, "pane"), (ShaderStage::Fragment, "field"), (ShaderStage::Fragment, "behind"), (ShaderStage::Fragment, "gleams_alone")] {
        let mut out = String::new();
        let pipeline = glsl::PipelineOptions { shader_stage: stage, entry_point: entry.into(), multiview: None };
        let mut writer = glsl::Writer::new(&mut out, &module, &info, &options, &pipeline, BoundsCheckPolicies::default()).unwrap();
        let told = writer.write().unwrap();
        for (handle, name) in &told.uniforms {
            out = out.replace(name, if module.global_variables[*handle].name.as_deref() == Some("u") { "Told" } else { "Other" });
        }
        for (name, at) in &told.texture_mapping {
            out = out.replace(name, module.global_variables[at.texture].name.as_deref().unwrap());
        }
        fs::write(format!("{}/{entry}.glsl", args[2]), out).unwrap();
    }
}
