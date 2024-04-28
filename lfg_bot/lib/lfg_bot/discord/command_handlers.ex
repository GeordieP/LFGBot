defmodule LfgBot.Discord.CommandHandlers do
  require Logger
  import Bitwise

  alias Nostrum.Api, as: DiscordAPI
  alias LfgBot.Discord.Consumer
  alias LfgBot.LfgSystem
  alias Nostrum.Constants.ApplicationCommandOptionType
  alias LfgBot.LfgSystem.{Session, RegisteredGuildChannel}
  alias Nostrum.Struct.{Interaction, User, Message, Embed}
  alias Nostrum.Struct.Component.{ActionRow, Button}
  alias Nostrum.Snowflake
  alias Nostrum.Struct.{ApplicationCommandInteractionData, Interaction}
  alias LfgBot.Discord.{InteractionHandlers, CommandHandlers, MessageHandlers}
  alias Nostrum.Struct.ApplicationCommandInteractionDataOption
  alias Nostrum.Constants

  # INFO: @command_name defined as a module attribute so it can be pattern matched

  @command_name_init "init"
  @command_name_lfg "lfg"

  @global_commands [
    %{
      name: @command_name_init,
      description: "Set up LFG Bot in the current channel"
    },
    %{
      name: @command_name_lfg,
      description: "Start a quick group",
      options: [
        %{
          name: "title",
          description: "title",
          # type 3 = STRING
          type: 3,
          required: true
        },
        %{
          name: "size",
          description: "number of players",
          # type 3 = INTEGER
          type: 4,
          required: false
        },
        %{
          name: "ping",
          description: "role to mention",
          # type 9 = MENTIONABLE
          type: 9,
          required: false
        },
        %{
          name: "message",
          description: "extra stuff to show in the group message",
          # type 3 = STRING
          type: 3,
          required: false
        }
      ]
    }
  ]

  def install_global_commands() do
    {:ok, _commands} = DiscordAPI.bulk_overwrite_global_application_commands(@global_commands)
    {:ok}
  end

  def install_guild_commands(_guilds) do
    {:not_implemented}
  end

  def delete_all_global_commands() do
    {:ok, commands} = DiscordAPI.get_global_application_commands()

    for %{id: command_id} <- commands do
      DiscordAPI.delete_global_application_command(command_id)
    end

    {:ok}
  end

  def delete_all_guild_commands(guild_id) do
    {:ok, commands} = DiscordAPI.get_guild_application_commands(guild_id)

    for %{id: command_id} <- commands do
      DiscordAPI.delete_guild_application_command(guild_id, command_id)
    end

    {:ok}
  end

  # -----

  def handle_command(
        %Interaction{
          channel_id: channel_id,
          guild_id: guild_id,
          user: %{id: invoker_user_id, username: invoker_user_name},
          data: %ApplicationCommandInteractionData{name: @command_name_init}
        } = interaction
      ) do
    Logger.debug(
      "[DISCORD EVENT] [REGISTER CHANNEL] invoker: #{invoker_user_name} #{invoker_user_id} | guild id: #{guild_id}"
    )

    {:ok} = InteractionHandlers.register_channel(interaction, guild_id, channel_id)
  end

  def handle_command(
        %Interaction{
          data: %ApplicationCommandInteractionData{
            name: "lfg",
            options: options
          },
          channel_id: channel_id,
          guild_id: guild_id,
          user: %Nostrum.Struct.User{
            id: invoker_user_id,
            username: invoker_user_name
          }
        } = interaction
      ) do
    Logger.debug(
      "[DISCORD EVENT] [START QUICK GROUP] invoker: #{invoker_user_name} #{invoker_user_id} | guild id: #{guild_id}"
    )

    options =
      for %ApplicationCommandInteractionDataOption{} = option <- options, into: %{} do
        case option do
          %{name: "title", type: 3} ->
            {:title, option.value}

          %{name: "description", type: 3} ->
            {:description, option.value}

          %{name: "size", type: 4} ->
            {:capacity, option.value}

          %{name: "ping", type: 9} ->
            {:id_to_ping, option.value}
        end
      end

    {:ok, %{id: setup_msg_id}} =
      DiscordAPI.create_message(channel_id,
        content: "Setting up..."
      )

    try do
      {:ok, _message} =
        DiscordAPI.edit_message(channel_id, setup_msg_id,
          content: "",
          embeds: build_embeds(options)
        )

      DiscordAPI.create_interaction_response(interaction, %{
        type: Constants.InteractionCallbackType.deferred_update_message()
      })
    rescue
      e ->
        DiscordAPI.delete_message(channel_id, setup_msg_id)
        reraise e, __STACKTRACE__
    end

    {:ok}
  end

  defp build_embeds(%{title: title} = data) do
    # TODO: move these to the input map
    joined_users = ["@gp"]
    queued_users = ["@user2"]

    description_str = Map.get(data, :description, "")
    capacity = Map.get(data, :capacity, 0)

    joined_count = length(joined_users)
    queued_count = length(queued_users)
    joined_count_str = "#{joined_count}/#{capacity}"
    queued_count_str = "#{queued_count}/#{capacity - joined_count}"

    joined_str = Enum.join(joined_users, ", ")
    queued_str = Enum.join(queued_users, ", ")
    queued_str = "these users: [#{queued_str}] want to join a full group"

    # TODO: i dont think this will actually trigger a ping, just show it in the embed.
    # TODO: doesn't even work right, it's showing the id in the message
    ping_str =
      case Map.get(data, :id_to_ping) do
        id_to_ping when is_number(id_to_ping) -> "<@#{id_to_ping}>"
        _ -> ""
      end

    description =
      """
      #{description_str}
      #{ping_str}

      #{joined_count_str} ▰  #{joined_str}
      ────
      #{queued_count_str} ▰  #{queued_str}
      """

    embed =
      %Embed{}
      |> Embed.put_color(0xFF6600)
      |> Embed.put_title(title)
      |> Embed.put_description(description)

    [embed]
  end
end
