# frozen_string_literal: true

module AppProfiler
  module Storage
    class BaseStorage
      class_attribute :bucket_name, default: "profiles"
      class_attribute :credentials, default: {}

      class << self
        def upload(_profile)
          raise NotImplementedError
        end

        def enqueue_upload(profile)
          mutex.synchronize do
            start_process_queue_thread

            @queue ||= init_queue
            begin
              @queue.push(profile, true) # non-blocking push, raises ThreadError if queue is full
              AppProfiler.profile_enqueue_success&.call
            rescue ThreadError
              AppProfiler.logger.info("[AppProfiler] upload queue is full, profile discarded")
              AppProfiler.profile_enqueue_failure&.call(profile)
            end
          end
        end

        private

        def mutex
          @mutex ||= Mutex.new
        end

        def init_queue
          @queue = SizedQueue.new(AppProfiler.upload_queue_max_length)
        end

        def start_process_queue_thread
          return if @process_queue_thread&.alive?

          @process_queue_thread = Thread.new do
            loop do
              process_queue
              sleep(AppProfiler.upload_queue_interval_secs)
            end
          end
          @process_queue_thread.priority = -1 # low priority
        end

        def process_queue
          queue = nil
          mutex.synchronize do
            break if @queue.nil? || @queue.empty?

            queue = @queue
            init_queue
          end

          return unless queue

          num_success = 0
          num_failures = 0
          queue.size.times do
            queue.pop(false).upload ? num_success += 1 : num_failures += 1
          end
          AppProfiler.after_process_queue&.call(num_success, num_failures)
        end
      end
    end
  end
end
