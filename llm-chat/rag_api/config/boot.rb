ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)

require "bundler/setup" # Set up gems listed in the Gemfile.
require "bootsnap/setup" # Speed up boot time by caching expensive operations.

# Load google-genai gem manually to bypass Zeitwerk's require interception
# The gem is set to require: false in Gemfile to prevent Bundler from auto-requiring it
begin
  # Find the gem specification
  gem_spec = Gem.loaded_specs['google-genai'] || Gem::Specification.find_by_name('google-genai')
  if gem_spec
    gem_lib_path = File.join(gem_spec.full_gem_path, 'lib')
    # Load files in order: first the base genai.rb, then client.rb
    genai_file = File.join(gem_lib_path, 'google', 'genai.rb')
    client_file = File.join(gem_lib_path, 'google', 'genai', 'client.rb')
    
    # Load base file first if it exists
    if File.exist?(genai_file)
      load genai_file
    end
    
    # Then load the client file
    if File.exist?(client_file)
      load client_file
    else
      # Fallback to require if file structure is different
      require "google/genai/client"
    end
  else
    # Fallback if gem spec not found
    require "google/genai/client"
  end
rescue LoadError, Gem::LoadError => e
  # Gem might not be available in all environments
  # Try normal require as last resort
  begin
    require "google/genai/client"
  rescue LoadError
    # Ignore if gem is not available
  end
end
