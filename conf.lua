-- window and module setup for prismward

function conf(t)
  t.identity = "prismward"
  t.version = "11.5"

  t.window.width = 1280
  t.window.height = 800
  t.window.title = "Prismward"
  t.window.vsync = true
  t.window.resizable = true
  t.window.minwidth = 640
  t.window.minheight = 400

  -- unused modules off for a faster boot; audio stays for the sfx synth
  t.modules.joystick = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.thread = false
end