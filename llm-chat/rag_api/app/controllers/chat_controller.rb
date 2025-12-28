class ChatController < ApplicationController
  require 'httparty'

  # POST /chat
  def ask
    question = params[:question]
    return render json: { error: "No question" }, status: 400 if question.blank?

    # 1️⃣ Embed the question using Gemini
    embedding = embed_question(question)

    # 2️⃣ Search RAG DB (top 3 chunks)
    chunks = search_rag(embedding, 3)

    # 3️⃣ Generate answer using Gemini (optional: concatenate chunks)
    answer = generate_answer(question, chunks)

    render json: { answer: answer }
  end

  private


  
  def embed_question(text)
    begin
      # Ensure the gem is loaded
      require 'google/genai/client' unless defined?(Google::Genai::Client)
      
      return nil unless defined?(Google::Genai::Client)
      
      api_key = ENV['GOOGLE_API_KEY']
      return nil if api_key.blank?
      
      client = Google::Genai::Client.new(api_key: api_key)
      api_client = client.instance_variable_get(:@api_client)
      
      # Use text-embedding-004 model with embedContent endpoint
      # Based on Python SDK: client.models.embed_content(model="text-embedding-004", contents=text)
      path = "v1beta/models/text-embedding-004:embedContent"
      body = {
        content: {
          parts: [{ text: text }]
        }
      }
      
      response = api_client.request(:post, path, body: body)
      response_json = JSON.parse(response.body)
      
      # Extract embedding from response
      # Python SDK returns: response.embeddings[0].values
      embedding = response_json.dig("embedding", "values")
      
      if embedding.nil?
        # Try alternative response format
        embedding = response_json.dig("embeddings", 0, "values")
      end
      
      if embedding.nil?
        Rails.logger.error("Gemini API returned no embedding: #{response_json}")
        return nil
      end
      
      embedding
    rescue => e
      Rails.logger.error("Gemini embedding error: #{e.message}")
      Rails.logger.error(e.backtrace.join("\n")) if e.backtrace
      nil
    end
  end
  
  
  

  def search_rag(question_embedding, top_k=3)
    return [] if question_embedding.nil? || question_embedding.empty?
    
    # Convert the embedding array to PostgreSQL vector format string
    # pgvector expects the format: [1.0,2.0,3.0,...]
    unless question_embedding.is_a?(Array)
      Rails.logger.error("Expected embedding to be an array, got: #{question_embedding.class}")
      return []
    end
    
    # Format as PostgreSQL vector string: [1.0,2.0,3.0,...]
    embedding_vector = "[#{question_embedding.join(',')}]"
    
    # Escape the vector string for SQL (though it should only contain numbers and brackets)
    escaped_vector = ActiveRecord::Base.connection.quote_string(embedding_vector)
    
    # Use direct SQL with proper escaping for pgvector
    # Note: pgvector requires the vector literal format, so we use string interpolation
    # The embedding is safe as it's an array of floats from our own API
    sql = <<-SQL
      SELECT content
      FROM documents
      WHERE embedding IS NOT NULL
      ORDER BY embedding <#> '#{escaped_vector}'::vector
      LIMIT #{top_k.to_i}
    SQL
    
    # Execute the query
    result = ActiveRecord::Base.connection.exec_query(sql)
    result.map { |row| row['content'] }
  rescue => e
    Rails.logger.error("RAG search error: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n")) if e.backtrace
    []
  end

  # def generate_answer(question, chunks)
  #   # For now, just return the context + question as placeholder
  #   context = chunks.join("\n")
  #   "Context:\n#{context}\n\nQuestion: #{question}\nAnswer:"
  # end
  
  def generate_answer(question, chunks)
    context = chunks.join("\n")

    begin
      require 'google/genai/client' unless defined?(Google::Genai::Client)
      
      api_key = ENV['GOOGLE_API_KEY']
      return "Sorry, API key is not configured." if api_key.blank?
      
      client = Google::Genai::Client.new(api_key: api_key)
      name='Ananta raj lamichhane'

      # prompt = <<~PROMPT
      #   You are an AI assistant. Use the following context to answer the question.
      #   Context:
      #   #{context}

      #   Question:
      #   #{question}

      #   Answer:
      # PROMPT
      prompt = <<~PROMPT
        You are #{name}, answering questions on your own website.
        If the answer is not in the context, say:
        "I don’t have information on that."

        Answer in a friendly, clear, and professional way, as if speaking to a potential client or future employer.
        Keep it short, natural, and human.

        Context:
        #{context}

        Question:
        #{question}

        Answer:
      PROMPT


      # Use API client directly
      api_client = client.instance_variable_get(:@api_client)
      
      # Use gemini-2.5-flash (fast and capable) as primary, with fallbacks
      # Based on the successful model listing, we know these work
      models_and_versions = [
        { version: "v1beta", model: "gemini-2.5-flash" },
        { version: "v1beta", model: "gemini-2.5-pro" },
        { version: "v1beta", model: "gemini-2.0-flash" },
        { version: "v1", model: "gemini-2.5-flash" },
        { version: "v1", model: "gemini-2.5-pro" }
      ]
      
      response_json = nil
      last_error = nil
      
      models_and_versions.each do |config|
        begin
          model_name = config[:model]
          version = config[:version]
          path = "#{version}/models/#{model_name}:generateContent"
          
          # Format contents properly
          contents = [{ role: 'user', parts: [{ text: prompt }] }]
          body = {
            contents: contents,
            generationConfig: {
              temperature: 0.2,
              maxOutputTokens: 2048
            }
          }
          
          Rails.logger.debug("Trying #{path}")
          response = api_client.request(:post, path, body: body)
          response_json = JSON.parse(response.body)
          
          # Check if we got a valid response
          if response_json["candidates"] && response_json["candidates"].any?
            Rails.logger.info("Successfully used model: #{model_name} with API version #{version}")
            # Extract text from response
            candidate = response_json["candidates"][0]
            
            # Check if response was truncated
            finish_reason = candidate["finishReason"]
            if finish_reason == "MAX_TOKENS"
              Rails.logger.warn("Response was truncated due to maxOutputTokens limit")
            end
            
            if candidate["content"] && candidate["content"]["parts"]
              text = candidate["content"]["parts"].map { |p| p["text"] }.join
              return text if text.present?
            end
          end
        rescue => e
          last_error = e
          Rails.logger.debug("#{path} failed: #{e.message}")
          next
        end
      end
      
      error_msg = last_error ? last_error.message : "No working model found"
      Rails.logger.error("All models failed. Last error: #{error_msg}")
      "Sorry, I could not generate an answer. Please check the API configuration."

    rescue => e
      Rails.logger.error("Gemini LLM error: #{e.message}")
      Rails.logger.error(e.backtrace.join("\n")) if e.backtrace
      "Sorry, an error occurred while generating the answer."
    end
  end
end
