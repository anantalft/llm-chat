# Load the Rails application.
require_relative "application"

# Configure Zeitwerk to ignore the google-genai gem before Rails initializes
# This must happen after application.rb is loaded but before initialize!
if defined?(Rails.autoloaders) && Gem.loaded_specs['google-genai']
  gem_path = Gem.loaded_specs['google-genai'].full_gem_path
  gem_lib_path = File.join(gem_path, 'lib')
  if File.directory?(gem_lib_path)
    Rails.autoloaders.main.ignore(gem_lib_path)
  end
end

# Initialize the Rails application.
Rails.application.initialize!
