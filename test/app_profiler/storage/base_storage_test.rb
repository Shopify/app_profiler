# frozen_string_literal: true

require "test_helper"

module AppProfiler
  module Storage
    class BaseStorageTest < AppProfiler::TestCase
      class UploadOnlyStorage < BaseStorage
        class << self
          def uploads
            @uploads ||= Queue.new
          end

          def upload(profile)
            uploads << [profile, Thread.current]
            true
          end
        end
      end

      class InlineStorage < BaseStorage
        class << self
          def upload(profile)
            profile
          end

          def enqueue_upload(profile)
            upload(profile)
          end
        end
      end

      setup do
        @old_storage = AppProfiler.storage
      end

      teardown do
        AppProfiler.storage = @old_storage
        AppProfiler.after_process_queue = nil
        reset_process_queue_thread(UploadOnlyStorage)
      end

      test ".enqueue_upload uploads from a background thread when a storage only defines upload" do
        AppProfiler.storage = UploadOnlyStorage
        processed = Queue.new
        AppProfiler.after_process_queue = ->(num_success, num_failures) { processed << [num_success, num_failures] }
        profile = BaseProfile.from_stackprof(stackprof_profile)

        profile.enqueue_upload

        uploaded_profile, thread = UploadOnlyStorage.uploads.pop(timeout: 5)
        assert_same(profile, uploaded_profile)
        assert_not_same(Thread.current, thread)
        assert_equal([1, 0], processed.pop(timeout: 5))
      end

      test ".enqueue_upload can be overridden by a storage" do
        AppProfiler.storage = InlineStorage
        profile = BaseProfile.from_stackprof(stackprof_profile)

        assert_same(profile, profile.enqueue_upload)
        assert_nil(InlineStorage.instance_variable_get(:@process_queue_thread))
      end

      test "FileStorage.enqueue_upload uploads inline" do
        AppProfiler.storage = FileStorage
        profile = BaseProfile.from_stackprof(stackprof_profile)

        assert_equal(profile.file, profile.enqueue_upload.url)
        assert_nil(FileStorage.instance_variable_get(:@process_queue_thread))
      end
    end
  end
end
