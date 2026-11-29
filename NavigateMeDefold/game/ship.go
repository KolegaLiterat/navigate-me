embedded_components {
  id: "body"
  type: "sprite"
  data: "default_animation: \"ship1\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ALPHA\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/tiles.tilesource\"\n"
  "}\n"
  ""
}
embedded_components {
  id: "lamp"
  type: "sprite"
  data: "default_animation: \"white\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ADD\n"
  "size {\n"
  "  x: 2.0\n"
  "  y: 2.0\n"
  "}\n"
  "size_mode: SIZE_MODE_MANUAL\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/white.atlas\"\n"
  "}\n"
  ""
  position {
    x: 0.0
    y: 3.0
    z: 0.1
  }
}
embedded_components {
  id: "scorch"
  type: "sprite"
  data: "default_animation: \"scorch1\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ALPHA\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/damage.atlas\"\n"
  "}\n"
  ""
  position {
    x: 0.0
    y: 0.0
    z: 0.05
  }
}
embedded_components {
  id: "flame_a"
  type: "sprite"
  data: "default_animation: \"flame_a0\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ADD\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/damage.atlas\"\n"
  "}\n"
  ""
  position {
    x: -2.0
    y: 2.0
    z: 0.12
  }
}
embedded_components {
  id: "flame_b"
  type: "sprite"
  data: "default_animation: \"flame_b0\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ADD\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/damage.atlas\"\n"
  "}\n"
  ""
  position {
    x: 3.0
    y: 1.0
    z: 0.12
  }
}
embedded_components {
  id: "smoke"
  type: "sprite"
  data: "default_animation: \"smoke0\"\n"
  "material: \"/builtins/materials/sprite.material\"\n"
  "blend_mode: BLEND_MODE_ALPHA\n"
  "textures {\n"
  "  sampler: \"texture_sampler\"\n"
  "  texture: \"/assets/damage.atlas\"\n"
  "}\n"
  ""
  position {
    x: 0.0
    y: 5.0
    z: 0.15
  }
}
