defmodule GRPC.RPCErrorTest do
  use GRPC.DataCase, async: true

  import GRPC.RPCError, only: [is_rpc_error: 2]

  alias GRPC.Status
  alias GRPC.RPCError

  defmodule HandlingWithFunctionGuard do
    @cancelled Status.cancelled()
    @unknown Status.unknown()

    def handle(err) when is_rpc_error(err, @cancelled) do
      :cancelled
    end

    def handle(err) when is_rpc_error(err, @unknown) do
      :unknown
    end

    def handle(_err) do
      :fallback
    end
  end

  describe "is_rpc_error/2 guard clause" do
    test "returns true for GRPC.RPCError structs with same status" do
      exception = GRPC.RPCError.new(:unknown)

      assert is_rpc_error(exception, Status.unknown())
    end

    test "returns false for GRPC.RPCError structs with different status" do
      exception = GRPC.RPCError.new(:unknown)

      refute is_rpc_error(exception, Status.cancelled())
    end

    test "returns false for others types of input" do
      exception = %{status: :unknown}

      refute is_rpc_error(exception, Status.unknown())
    end

    test "supports clause guarding in function heads" do
      assert HandlingWithFunctionGuard.handle(GRPC.RPCError.new(:unknown)) == :unknown
      assert HandlingWithFunctionGuard.handle(GRPC.RPCError.new(:cancelled)) == :cancelled
      assert HandlingWithFunctionGuard.handle(GRPC.RPCError.new(:not_found)) == :fallback
    end
  end

  describe "new/1" do
    test "creates the GRPC.RPCError struct with a default message" do
      assert %RPCError{status: code, message: message} = RPCError.new(:unknown)
      assert code == Status.unknown()
      refute is_nil(message)
    end

    test "creates the GRPC.RPCError struct with its own predefined message and status code" do
      # small sampling of statuses. ok must be here because its an edge case
      for status_name <- [:ok, :cancelled, :unknown] do
        status = apply(Status, status_name, [])

        assert %RPCError{status: status, message: Status.status_message(status)} ==
                 RPCError.new(status_name)
      end
    end
  end

  describe "error details support" do
    test "creates error with details using exception/3" do
      details = [
        Google.Protobuf.Any.new(%Google.Rpc.ErrorInfo{
          reason: "QUOTA_EXCEEDED",
          domain: "googleapis.com"
        })
      ]

      error = RPCError.exception(:resource_exhausted, "Quota exceeded", details)

      assert error.status == Status.resource_exhausted()
      assert error.message == "Quota exceeded"
      assert error.details == details
    end

    test "creates error without details (backward compatibility)" do
      error = RPCError.exception(:not_found, "Resource not found")

      assert error.status == Status.not_found()
      assert error.message == "Resource not found"
      assert error.details == nil
    end

    test "with_detail/3 creates error with single detail" do
      error_info = %Google.Rpc.ErrorInfo{
        reason: "USER_NOT_FOUND",
        domain: "myservice.com"
      }

      error = RPCError.with_detail(:not_found, "User not found", error_info)

      assert error.status == Status.not_found()
      assert error.message == "User not found"
      assert length(error.details) == 1
    end

    test "get_detail/2 extracts specific detail type" do
      error_info = %Google.Rpc.ErrorInfo{
        reason: "USER_NOT_FOUND",
        domain: "myservice.com"
      }

      error = RPCError.with_detail(:not_found, "User not found", error_info)
      extracted = RPCError.get_detail(error, Google.Rpc.ErrorInfo)

      assert extracted.reason == "USER_NOT_FOUND"
      assert extracted.domain == "myservice.com"
    end

    test "get_detail/2 returns nil when detail type not found" do
      error_info = %Google.Rpc.ErrorInfo{
        reason: "USER_NOT_FOUND",
        domain: "myservice.com"
      }

      error = RPCError.with_detail(:not_found, "User not found", error_info)
      extracted = RPCError.get_detail(error, Google.Rpc.QuotaFailure)

      assert extracted == nil
    end

    test "get_details/1 returns all details" do
      details = [
        Google.Protobuf.Any.new(%Google.Rpc.ErrorInfo{
          reason: "QUOTA_EXCEEDED",
          domain: "googleapis.com"
        })
      ]

      error = RPCError.exception(:resource_exhausted, "Quota exceeded", details)
      all_details = RPCError.get_details(error)

      assert all_details == details
    end

    test "has_details?/1 returns true when error has details" do
      error = RPCError.with_detail(:not_found, "User not found", %Google.Rpc.ErrorInfo{
        reason: "USER_NOT_FOUND",
        domain: "myservice.com"
      })

      assert RPCError.has_details?(error) == true
    end

    test "has_details?/1 returns false when error has no details" do
      error = RPCError.exception(:not_found, "Resource not found")

      assert RPCError.has_details?(error) == false
    end

    test "has_details?/1 returns false when details is empty list" do
      error = RPCError.exception(:not_found, "Resource not found", [])

      assert RPCError.has_details?(error) == false
    end
  end
end
