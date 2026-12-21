# EXCEPTION: TYPESCRIPT-FIRST-POLICY — tests the Ruby image pipeline inside the Ruby-only runtime.
require 'tmpdir'
require 'image_processing/vips'
require 'json'

Dir.mktmpdir('gv-image-compatibility') do |directory|
  source = File.join(directory, 'synthetic.png')
  Vips::Image.black(8, 8).write_to_file(source)
  # Chatwoot loads Rails 7.0 defaults: ActiveStorage uses Vips, not MiniMagick.
  %w[png jpg].each do |format|
    result = ImageProcessing::Vips.source(source).resize_to_limit(4, 4).convert(format).call
    image = Vips::Image.new_from_file(result.path)
    raise "Vips #{format} resize regressed" unless image.width == 4 && image.height == 4
    result.close!
  end
end
puts JSON.generate(image_processing: ImageProcessing::VERSION, vips: Vips.version_string,
  activeStorageVipsPngAndJpeg: true)
