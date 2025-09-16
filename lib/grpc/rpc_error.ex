defmodule GRPC.RPCError do
  @moduledoc """
  The RPC error raised in server side and got in client side.

  ## Basic Usage

      # server side
      raise GRPC.RPCError, status: :unknown # preferred
      raise GRPC.RPCError, status: GRPC.Status.unknown, message: "error message"

      # client side
      {:error, error} = Your.Stub.unary_call(channel, request)

  ## Error Details Support

  gRPC errors can include structured error details following the `google.rpc.Status` specification:

      # Creating errors with details
      quota_failure = %Google.Rpc.QuotaFailure{
        violations: [%Google.Rpc.QuotaFailure.Violation{
          subject: "projects/my-project",
          description: "Daily quota exceeded"
        }]
      }

      error = GRPC.RPCError.with_detail(:resource_exhausted, "Quota exceeded", quota_failure)
      raise error

      # Or using exception/3 with multiple details
      details = [
        Google.Protobuf.Any.new(quota_failure),
        Google.Protobuf.Any.new(retry_info)
      ]

      raise GRPC.RPCError, status: :resource_exhausted, message: "Quota exceeded", details: details

      # Extracting error details
      case error do
        %GRPC.RPCError{} = rpc_error ->
          if GRPC.RPCError.has_details?(rpc_error) do
            quota_failure = GRPC.RPCError.get_detail(rpc_error, Google.Rpc.QuotaFailure)
            # Handle quota failure...
          end
      end

  ## Error Handling with Guards

  Error handling can be done with the `is_rpc_error/2` guard:

      cond do
        is_rpc_error(error, GRPC.Status.not_found()) ->
          do_something_when_not_found()

        is_rpc_error(error, GRPC.Status.out_of_range()) ->
          do_something_when_out_of_range()

        true ->
          fallback_code()
      end

  Another option is for the error handling to be written into a multi-clause function.
  In such case we must define module attributes for each of the errors we want because
  the functions in `GRPC.Status` can't be called directly inside the guard.

      ...
      handle_error(error)
      ...

      @not_found GRPC.Status.not_found()
      @out_of_range GRPC.Status.out_of_range()

      defp handle_error(error) when is_rpc_error(error, @not_found) do
        # not found
      end

      defp handle_error(error) when is_rpc_error(error, @out_of_range) do
        # out of range
      end

      defp handle_error(error) do
        # fallback
      end

  See `GRPC.Status` for more details on possible statuses.

  ## Standard Error Detail Types

  The following standard error detail types are available:

  - `Google.Rpc.ErrorInfo` - Provides structured details about the error
  - `Google.Rpc.QuotaFailure` - Describes quota violations
  - `Google.Rpc.PreconditionFailure` - Describes precondition failures
  - `Google.Rpc.BadRequest` - Describes client request problems
  - `Google.Rpc.Help` - Provides help links or suggestions
  - `Google.Rpc.LocalizedMessage` - Provides localized error messages

  For a complete list, see the `google.rpc.error_details` protobuf specification.
  """

  defexception [:status, :message, :details]

  defguard is_rpc_error(e, status) when is_struct(e, __MODULE__) and e.status == status

  @type t :: %__MODULE__{
          status: GRPC.Status.t(),
          message: String.t(),
          details: [Google.Protobuf.Any.t()] | nil
        }

  alias GRPC.Status

  @spec new(status :: atom()) :: t()
  def new(status) when is_atom(status) do
    exception(status: status)
  end

  @spec exception(args :: list()) :: t()
  def exception(args) when is_list(args) do
    error = parse_args(args, %__MODULE__{})

    %{error | message: error.message || Status.status_message(error.status)}
  end

  defp parse_args([], acc), do: acc

  defp parse_args([{:status, status} | t], acc) when is_integer(status) do
    acc = %{acc | status: status}
    parse_args(t, acc)
  end

  defp parse_args([{:status, status} | t], acc) when is_atom(status) do
    acc = %{acc | status: apply(GRPC.Status, status, [])}
    parse_args(t, acc)
  end

  defp parse_args([{:message, message} | t], acc) when is_binary(message) do
    acc = %{acc | message: message}
    parse_args(t, acc)
  end

  defp parse_args([{:details, details} | t], acc) when is_list(details) do
    acc = %{acc | details: details}
    parse_args(t, acc)
  end

  @spec exception(status :: Status.t() | atom(), message :: String.t()) :: t()
  def exception(status, message) when is_atom(status) do
    %GRPC.RPCError{status: apply(GRPC.Status, status, []), message: message}
  end

  def exception(status, message) when is_integer(status) do
    %GRPC.RPCError{status: status, message: message}
  end

  @spec exception(status :: Status.t() | atom(), message :: String.t(), details :: [Google.Protobuf.Any.t()]) :: t()
  def exception(status, message, details) when is_atom(status) and is_list(details) do
    %GRPC.RPCError{status: apply(GRPC.Status, status, []), message: message, details: details}
  end

  def exception(status, message, details) when is_integer(status) and is_list(details) do
    %GRPC.RPCError{status: status, message: message, details: details}
  end

  @doc """
  Create an error with a single error detail of a specific type.

  ## Examples

      iex> quota_failure = %Google.Rpc.QuotaFailure{violations: [...]}
      iex> GRPC.RPCError.with_detail(:resource_exhausted, "Quota exceeded", quota_failure)
  """
  @spec with_detail(Status.t() | atom(), String.t(), struct()) :: t()
  def with_detail(status, message, detail) when is_struct(detail) do
    any_detail = Google.Protobuf.Any.new(detail)
    exception(status, message, [any_detail])
  end

  @doc """
  Extract error details of a specific type from an RPCError.

  Returns the first detail of the specified type, or nil if not found.

  ## Examples

      iex> GRPC.RPCError.get_detail(error, Google.Rpc.QuotaFailure)
      %Google.Rpc.QuotaFailure{...}
  """
  @spec get_detail(t(), module()) :: struct() | nil
  def get_detail(%__MODULE__{details: details}, detail_type) when is_list(details) do
    Enum.find_value(details, fn any ->
      case Google.Protobuf.Any.decode(any, detail_type) do
        {:ok, detail} -> detail
        _ -> nil
      end
    end)
  end

  def get_detail(%__MODULE__{details: nil}, _detail_type), do: nil

  @doc """
  Get all error details from an RPCError as a list of Google.Protobuf.Any.

  ## Examples

      iex> GRPC.RPCError.get_details(error)
      [%Google.Protobuf.Any{...}, ...]
  """
  @spec get_details(t()) :: [Google.Protobuf.Any.t()] | nil
  def get_details(%__MODULE__{details: details}), do: details

  @doc """
  Check if an RPCError has details.

  ## Examples

      iex> GRPC.RPCError.has_details?(error)
      true
  """
  @spec has_details?(t()) :: boolean()
  def has_details?(%__MODULE__{details: details}) when is_list(details) and details != [], do: true
  def has_details?(_), do: false
end
