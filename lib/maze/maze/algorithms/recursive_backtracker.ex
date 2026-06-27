defmodule Maze.Algorithms.RecursiveBacktracker do
  @moduledoc """
  Recursive Backtracker (depth-first search) maze generator.

  Works with any grid module that implements:
    - `unvisited_neighbours/2`
    - `weave_candidates/2`
    - `link/3`

  Weaving support (over/under crossings) is available for grid modules that
  also implement `add_crossing/3`.  For hex and triangular grids,
  `weave_candidates/2` returns `[]` so weaving never occurs.

  ## Stepwise API

  Use `init/2` and `step/1` to drive the algorithm one DFS step at a time,
  for animation purposes:

      state = RecursiveBacktracker.init(grid, start: {0, 0})
      {:continue, state} = RecursiveBacktracker.step(state)
      # state.grid holds the in-progress grid
      # state.stack holds [current_cell | rest_of_stack]

  """

  @default_weave_probability 0.3

  defstruct [:grid, :mod, :stack, :weave_prob]

  @type t :: %__MODULE__{
          grid: struct(),
          mod: module(),
          stack: [term()],
          weave_prob: float()
        }

  @doc """
  Initialise a stepwise animation state without running the algorithm.

  Returns a `%RecursiveBacktracker{}` struct that can be passed to `step/1`.

  Options:
    - `:start` — starting cell id (default: `{0, 0}`)
    - `:weave_probability` — float controlling weave frequency (default: `#{@default_weave_probability}`)
  """
  @spec init(struct(), keyword()) :: t()
  def init(%{__struct__: grid_mod} = grid, opts \\ []) do
    start = Keyword.get(opts, :start, {0, 0})
    weave_prob = Keyword.get(opts, :weave_probability, @default_weave_probability)
    %__MODULE__{grid: grid, mod: grid_mod, stack: [start], weave_prob: weave_prob}
  end

  @doc """
  Advance the DFS algorithm by one step.

  Returns `{:done, grid}` when the maze is complete, or
  `{:continue, new_state}` with the updated state.  When `:continue` is
  returned, `new_state.stack` is always non-empty and `hd(new_state.stack)`
  is the currently active cell.
  """
  @spec step(t()) :: {:done, struct()} | {:continue, t()}
  def step(%__MODULE__{stack: []} = state), do: {:done, state.grid}

  def step(%__MODULE__{} = state) do
    %{grid: grid, mod: mod, stack: [current | rest], weave_prob: weave_prob} = state
    candidates = select_candidates(grid, mod, current, weave_prob)

    if candidates == [] do
      # Backtrack: pop current off the stack
      if rest == [] do
        {:done, grid}
      else
        {:continue, %{state | stack: rest}}
      end
    else
      chosen = Enum.random(candidates)
      {new_grid, next_cell} = apply_move(grid, mod, current, chosen)
      {:continue, %{state | grid: new_grid, stack: [next_cell, current | rest]}}
    end
  end

  @doc """
  Run the algorithm on `grid` and return the completed grid.

  The grid module is detected automatically from the struct type.

  Options:
    - `:start` — starting cell id `{row, col}` (default: `{0, 0}`)
    - `:weave_probability` — float `0.0–1.0` controlling how often a weave
      move is attempted when available (default: `#{@default_weave_probability}`)
  """
  @spec on(struct(), keyword()) :: struct()
  def on(grid, opts \\ []) do
    grid |> init(opts) |> run_to_completion()
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp run_to_completion(state) do
    case step(state) do
      {:done, grid} -> grid
      {:continue, state2} -> run_to_completion(state2)
    end
  end

  # Select the candidate move list for the current cell.
  # Normal neighbours are always preferred; weaves are included with probability
  # weave_prob when the cell has no unvisited direct neighbours.
  defp select_candidates(grid, mod, id, weave_prob) do
    normal = mod.unvisited_neighbours(grid, id)
    weaves = mod.weave_candidates(grid, id)

    cond do
      normal != [] and weaves == [] ->
        normal

      normal != [] ->
        if :rand.uniform() <= weave_prob, do: normal ++ weaves, else: normal

      weaves != [] and :rand.uniform() <= weave_prob ->
        weaves

      true ->
        []
    end
  end

  # Apply a weave move: {beyond_id, crossing_id, over_direction}.
  defp apply_move(grid, mod, current, {beyond_id, crossing_id, over_direction})
       when over_direction in [:north_south, :east_west] do
    new_grid =
      grid
      |> mod.add_crossing(crossing_id, over_direction)
      |> mod.link(current, crossing_id)
      |> mod.link(crossing_id, beyond_id)

    {new_grid, beyond_id}
  end

  # Apply a normal move: link current → neighbour_id.
  defp apply_move(grid, mod, current, neighbour_id) do
    new_grid = mod.link(grid, current, neighbour_id)
    {new_grid, neighbour_id}
  end
end
