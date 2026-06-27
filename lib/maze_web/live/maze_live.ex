defmodule MazeWeb.MazeLive do
  @moduledoc """
  LiveView for displaying and regenerating mazes.

  Supports four grid types:
    - rectangular  — inset wall rendering, optional weaving
    - hexagonal    — pointy-top hex cells
    - triangular   — alternating up/down triangles
    - spectre      — aperiodic Smith–Myers–Kaplan–Goodman-Strauss monotile

  ## Animation mode

  Clicking "Animate" runs the Recursive Backtracker step-by-step, colouring:
    - grey   — unvisited cells
    - blue   — cells on the DFS backtrack stack
    - green  — the currently active cell
    - white  — carved corridors
  """

  use MazeWeb, :live_view

  alias Maze.Algorithms.RecursiveBacktracker
  alias Maze.Grid
  alias Maze.HexGrid
  alias Maze.SpectreGrid
  alias Maze.TriGrid
  alias MazeWeb.Components.HexMazeSvg
  alias MazeWeb.Components.MazeSvg
  alias MazeWeb.Components.SpectreMazeSvg
  alias MazeWeb.Components.TriMazeSvg

  @default_rows 30
  @default_cols 40
  @default_cell_size 25
  @default_weave_probability 0.3
  @default_grid_type :rectangular
  @default_show_shadows true
  @default_spectre_depth 3
  @default_animation_speed 50

  @impl true
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(:rows, @default_rows)
      |> assign(:cols, @default_cols)
      |> assign(:cell_size, @default_cell_size)
      |> assign(:weave_probability, @default_weave_probability)
      |> assign(:grid_type, @default_grid_type)
      |> assign(:show_shadows, @default_show_shadows)
      |> assign(:spectre_depth, @default_spectre_depth)
      |> assign(:animating, false)
      |> assign(:algo_state, nil)
      |> assign(:animation_speed, @default_animation_speed)
      |> assign(:current_cell, nil)
      |> assign(:stack_cells, MapSet.new())
      |> generate_maze()

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <h1 class="text-2xl font-bold">Maze Generator</h1>

        <form phx-submit="update_params" class="flex flex-wrap gap-4 items-end">
          <div class="flex flex-col gap-1">
            <label class="text-sm font-medium">Grid type</label>
            <select name="grid_type" class="select select-bordered" disabled={@animating}>
              <option value="rectangular" selected={@grid_type == :rectangular}>Rectangular</option>
              <option value="hex" selected={@grid_type == :hex}>Hexagonal</option>
              <option value="tri" selected={@grid_type == :tri}>Triangular</option>
              <option value="spectre" selected={@grid_type == :spectre}>Spectre (aperiodic)</option>
            </select>
          </div>

          <div :if={@grid_type != :spectre} class="flex flex-col gap-1">
            <label class="text-sm font-medium">Rows</label>
            <input
              type="number"
              name="rows"
              value={@rows}
              min="5"
              max="500"
              class="input input-bordered w-20"
              disabled={@animating}
            />
          </div>

          <div :if={@grid_type != :spectre} class="flex flex-col gap-1">
            <label class="text-sm font-medium">Cols</label>
            <input
              type="number"
              name="cols"
              value={@cols}
              min="5"
              max="500"
              class="input input-bordered w-20"
              disabled={@animating}
            />
          </div>

          <div class="flex flex-col gap-1">
            <label class="text-sm font-medium">Cell size (px)</label>
            <input
              type="number"
              name="cell_size"
              value={@cell_size}
              min="5"
              max="60"
              class="input input-bordered w-24"
              disabled={@animating}
            />
          </div>

          <div :if={@grid_type == :rectangular} class="flex flex-col gap-1">
            <label class="text-sm font-medium">Weave probability</label>
            <input
              type="number"
              name="weave_probability"
              value={@weave_probability}
              min="0"
              max="1"
              step="0.05"
              class="input input-bordered w-24"
              disabled={@animating}
            />
          </div>

          <div :if={@grid_type == :spectre} class="flex flex-col gap-1">
            <label class="text-sm font-medium">Depth (2–4)</label>
            <input
              type="number"
              name="spectre_depth"
              value={@spectre_depth}
              min="2"
              max="4"
              class="input input-bordered w-20"
              disabled={@animating}
            />
          </div>

          <button type="submit" class="btn btn-primary" disabled={@animating}>Apply</button>
        </form>

        <div class="flex flex-wrap gap-2 items-center">
          <button phx-click="regenerate" class="btn btn-secondary" disabled={@animating}>
            Regenerate
          </button>

          <%= if @animating do %>
            <button phx-click="stop_animation" class="btn btn-warning">Stop</button>
          <% else %>
            <button phx-click="start_animation" class="btn btn-success">Animate</button>
          <% end %>

          <button id="download-svg-btn" phx-hook=".DownloadSvg" class="btn btn-outline">
            Download SVG
          </button>
          <button
            :if={@grid_type == :rectangular}
            phx-click="toggle_shadows"
            class="btn btn-ghost btn-sm"
            disabled={@animating}
          >
            Shadows: {if @show_shadows, do: "on", else: "off"}
          </button>

          <div class="flex flex-col gap-1">
            <label class="text-sm font-medium">Speed ({@animation_speed} ms/step)</label>
            <form phx-change="set_speed">
              <div id="speed-slider-wrapper" phx-update="ignore">
                <input
                  type="range"
                  name="speed"
                  min="1"
                  max="500"
                  value={@animation_speed}
                  class="range range-sm w-40"
                />
              </div>
            </form>
          </div>
        </div>

        <script :type={Phoenix.LiveView.ColocatedHook} name=".DownloadSvg">
          export default {
            mounted() {
              this.el.addEventListener("click", () => {
                const svg = document.querySelector("#maze-svg svg")
                const xml = new XMLSerializer().serializeToString(svg)
                const blob = new Blob([xml], { type: "image/svg+xml;charset=utf-8" })
                const url = URL.createObjectURL(blob)
                const a = document.createElement("a")
                a.href = url
                a.download = "maze.svg"
                document.body.appendChild(a)
                a.click()
                document.body.removeChild(a)
                URL.revokeObjectURL(url)
              })
            }
          }
        </script>

        <div id="maze-svg" class="overflow-auto">
          <%= case @grid_type do %>
            <% :rectangular -> %>
              <MazeSvg.render
                grid={@grid}
                cell_size={@cell_size}
                show_shadows={@show_shadows}
                current_cell={@current_cell}
                stack_cells={@stack_cells}
              />
            <% :hex -> %>
              <HexMazeSvg.render
                grid={@grid}
                cell_size={@cell_size}
                current_cell={@current_cell}
                stack_cells={@stack_cells}
              />
            <% :tri -> %>
              <TriMazeSvg.render
                grid={@grid}
                cell_size={@cell_size}
                current_cell={@current_cell}
                stack_cells={@stack_cells}
              />
            <% :spectre -> %>
              <SpectreMazeSvg.render
                grid={@grid}
                cell_size={@cell_size}
                current_cell={@current_cell}
                stack_cells={@stack_cells}
              />
          <% end %>
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("regenerate", _params, socket) do
    {:noreply, generate_maze(socket)}
  end

  @impl true
  def handle_event("toggle_shadows", _params, socket) do
    {:noreply, assign(socket, :show_shadows, not socket.assigns.show_shadows)}
  end

  @impl true
  def handle_event("update_params", _params, %{assigns: %{animating: true}} = socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("update_params", params, socket) do
    grid_type = parse_grid_type(params["grid_type"])

    socket =
      socket
      |> assign(:grid_type, grid_type)
      |> assign(:rows, parse_int(params["rows"], @default_rows, 5, 500))
      |> assign(:cols, parse_int(params["cols"], @default_cols, 5, 500))
      |> assign(:cell_size, parse_int(params["cell_size"], @default_cell_size, 5, 60))
      |> assign(
        :weave_probability,
        parse_float(params["weave_probability"], @default_weave_probability, 0.0, 1.0)
      )
      |> assign(
        :spectre_depth,
        parse_int(params["spectre_depth"], @default_spectre_depth, 2, 4)
      )
      |> generate_maze()

    {:noreply, socket}
  end

  @impl true
  def handle_event("start_animation", _params, socket) do
    %{grid_type: grid_type, weave_probability: weave_prob} = socket.assigns

    algo_opts =
      case grid_type do
        :rectangular -> [weave_probability: weave_prob]
        :hex -> [weave_probability: 0.0]
        :tri -> [weave_probability: 0.0]
        :spectre -> [start: 0, weave_probability: 0.0]
      end

    empty_grid = build_empty_grid(socket)
    algo_state = RecursiveBacktracker.init(empty_grid, algo_opts)
    [start_cell | _] = algo_state.stack

    socket =
      socket
      |> assign(:animating, true)
      |> assign(:algo_state, algo_state)
      |> assign(:grid, empty_grid)
      |> assign(:current_cell, start_cell)
      |> assign(:stack_cells, MapSet.new())

    Process.send_after(self(), :animation_tick, socket.assigns.animation_speed)
    {:noreply, socket}
  end

  @impl true
  def handle_event("stop_animation", _params, socket) do
    socket =
      socket
      |> assign(:animating, false)
      |> assign(:algo_state, nil)
      |> assign(:grid, build_empty_grid(socket))
      |> assign(:current_cell, nil)
      |> assign(:stack_cells, MapSet.new())

    {:noreply, socket}
  end

  @impl true
  def handle_event("set_speed", %{"speed" => speed}, socket) do
    {:noreply,
     assign(socket, :animation_speed, parse_int(speed, @default_animation_speed, 1, 500))}
  end

  @impl true
  def handle_info(:animation_tick, %{assigns: %{animating: false}} = socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info(:animation_tick, socket) do
    case RecursiveBacktracker.step(socket.assigns.algo_state) do
      {:continue, new_state} ->
        [current | rest] = new_state.stack

        socket =
          socket
          |> assign(:algo_state, new_state)
          |> assign(:grid, new_state.grid)
          |> assign(:current_cell, current)
          |> assign(:stack_cells, MapSet.new(rest))

        Process.send_after(self(), :animation_tick, socket.assigns.animation_speed)
        {:noreply, socket}

      {:done, final_grid} ->
        {:noreply,
         assign(socket,
           animating: false,
           algo_state: nil,
           grid: final_grid,
           current_cell: nil,
           stack_cells: MapSet.new()
         )}
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp build_empty_grid(socket) do
    %{
      rows: rows,
      cols: cols,
      grid_type: grid_type,
      spectre_depth: spectre_depth
    } = socket.assigns

    case grid_type do
      :rectangular -> Grid.new(rows, cols)
      :hex -> HexGrid.new(rows, cols)
      :tri -> TriGrid.new(rows, cols)
      :spectre -> SpectreGrid.new(spectre_depth)
    end
  end

  defp generate_maze(socket) do
    %{
      rows: rows,
      cols: cols,
      grid_type: grid_type,
      weave_probability: weave_prob,
      spectre_depth: spectre_depth
    } = socket.assigns

    grid =
      case grid_type do
        :rectangular ->
          rows
          |> Grid.new(cols)
          |> RecursiveBacktracker.on(weave_probability: weave_prob)

        :hex ->
          rows
          |> HexGrid.new(cols)
          |> RecursiveBacktracker.on(weave_probability: 0.0)

        :tri ->
          rows
          |> TriGrid.new(cols)
          |> RecursiveBacktracker.on(weave_probability: 0.0)

        :spectre ->
          spectre_depth
          |> SpectreGrid.new()
          |> RecursiveBacktracker.on(start: 0, weave_probability: 0.0)
      end

    assign(socket, :grid, grid)
  end

  defp parse_grid_type("hex"), do: :hex
  defp parse_grid_type("tri"), do: :tri
  defp parse_grid_type("spectre"), do: :spectre
  defp parse_grid_type(_), do: :rectangular

  defp parse_int(value, default, min, max) do
    case Integer.parse(to_string(value)) do
      {n, ""} -> n |> max(min) |> min(max)
      _ -> default
    end
  end

  defp parse_float(value, default, min, max) do
    case Float.parse(to_string(value)) do
      {f, ""} -> f |> max(min) |> min(max)
      _ -> default
    end
  end
end
